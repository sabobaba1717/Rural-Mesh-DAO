(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_NETWORK_NOT_FOUND (err u201))
(define-constant ERR_INVALID_METRICS (err u202))
(define-constant ERR_REPORT_TOO_EARLY (err u203))
(define-constant ERR_ALREADY_VERIFIED (err u204))
(define-constant ERR_INSUFFICIENT_REPUTATION (err u205))
(define-constant ERR_INVALID_RATING (err u206))
(define-constant ERR_NOT_OPERATOR (err u207))
(define-constant ERR_VERIFICATION_PERIOD_ENDED (err u208))
(define-constant ERR_INVALID_PERCENTAGE (err u209))

(define-constant MIN_UPTIME_PERCENTAGE u85)
(define-constant MIN_SPEED_MBPS u10)
(define-constant REPORT_INTERVAL u144)
(define-constant VERIFICATION_WINDOW u72)
(define-constant BASE_REPUTATION u100)
(define-constant MAX_REPUTATION u200)
(define-constant MIN_REPUTATION u0)

(define-data-var next-report-id uint u1)
(define-data-var total-reports uint u0)
(define-data-var quality-threshold uint u80)

(define-map network-operators uint principal)
(define-map operator-reputation principal uint)
(define-map operator-last-report principal uint)

(define-map performance-reports
  uint
  {
    network-id: uint,
    operator: principal,
    report-height: uint,
    uptime-percentage: uint,
    avg-speed-mbps: uint,
    connected-devices: uint,
    data-transferred-gb: uint,
    downtime-incidents: uint,
    maintenance-hours: uint,
    verified: bool,
    verification-count: uint,
    quality-score: uint
  }
)

(define-map report-verifications
  {report-id: uint, verifier: principal}
  {
    verified-at: uint,
    uptime-confirmed: bool,
    speed-confirmed: bool,
    overall-rating: uint
  }
)

(define-map network-quality-history
  uint
  {
    avg-uptime: uint,
    avg-speed: uint,
    total-reports: uint,
    last-quality-score: uint,
    reputation-trend: int
  }
)

(define-map operator-penalties
  principal
  {
    warning-count: uint,
    penalty-amount: uint,
    last-penalty-height: uint,
    probation-end: uint
  }
)

(define-public (register-network-operator (network-id uint) (operator principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (map-set network-operators network-id operator)
    (map-set operator-reputation operator BASE_REPUTATION)
    (ok true)
  )
)

(define-public (submit-performance-report
  (network-id uint)
  (uptime-percentage uint)
  (avg-speed-mbps uint)
  (connected-devices uint)
  (data-transferred-gb uint)
  (downtime-incidents uint)
  (maintenance-hours uint)
)
  (let
    (
      (report-id (var-get next-report-id))
      (operator tx-sender)
      (current-height stacks-block-height)
      (last-report-height (default-to u0 (map-get? operator-last-report operator)))
      (expected-operator (map-get? network-operators network-id))
      (quality-score (calculate-quality-score uptime-percentage avg-speed-mbps downtime-incidents))
    )
    (asserts! (is-some expected-operator) ERR_NETWORK_NOT_FOUND)
    (asserts! (is-eq operator (unwrap-panic expected-operator)) ERR_NOT_OPERATOR)
    (asserts! (>= current-height (+ last-report-height REPORT_INTERVAL)) ERR_REPORT_TOO_EARLY)
    (asserts! (<= uptime-percentage u100) ERR_INVALID_PERCENTAGE)
    (asserts! (> avg-speed-mbps u0) ERR_INVALID_METRICS)
    
    (map-set performance-reports report-id {
      network-id: network-id,
      operator: operator,
      report-height: current-height,
      uptime-percentage: uptime-percentage,
      avg-speed-mbps: avg-speed-mbps,
      connected-devices: connected-devices,
      data-transferred-gb: data-transferred-gb,
      downtime-incidents: downtime-incidents,
      maintenance-hours: maintenance-hours,
      verified: false,
      verification-count: u0,
      quality-score: quality-score
    })
    
    (map-set operator-last-report operator current-height)
    (var-set next-report-id (+ report-id u1))
    (var-set total-reports (+ (var-get total-reports) u1))
    
    (update-network-quality-history network-id uptime-percentage avg-speed-mbps quality-score)
    (update-operator-reputation operator quality-score)
    
    (ok report-id)
  )
)

(define-public (verify-network-report
  (report-id uint)
  (uptime-confirmed bool)
  (speed-confirmed bool)
  (overall-rating uint)
)
  (let
    (
      (report (unwrap! (map-get? performance-reports report-id) ERR_NETWORK_NOT_FOUND))
      (verifier tx-sender)
      (current-height stacks-block-height)
      (verification-deadline (+ (get report-height report) VERIFICATION_WINDOW))
    )
    (asserts! (<= current-height verification-deadline) ERR_VERIFICATION_PERIOD_ENDED)
    (asserts! (>= overall-rating u1) ERR_INVALID_RATING)
    (asserts! (<= overall-rating u10) ERR_INVALID_RATING)
    (asserts! (is-none (map-get? report-verifications {report-id: report-id, verifier: verifier})) ERR_ALREADY_VERIFIED)
    
    (map-set report-verifications {report-id: report-id, verifier: verifier} {
      verified-at: current-height,
      uptime-confirmed: uptime-confirmed,
      speed-confirmed: speed-confirmed,
      overall-rating: overall-rating
    })
    
    (let
      (
        (new-verification-count (+ (get verification-count report) u1))
        (updated-report (merge report {verification-count: new-verification-count}))
      )
      (map-set performance-reports report-id updated-report)
      
      (if (>= new-verification-count u3)
        (begin
          (map-set performance-reports report-id (merge updated-report {verified: true}))
          (ok true)
        )
        (ok true)
      )
    )
  )
)

(define-public (issue-performance-penalty (operator principal) (penalty-type (string-ascii 20)))
  (let
    (
      (current-penalties (default-to {warning-count: u0, penalty-amount: u0, last-penalty-height: u0, probation-end: u0} 
                                     (map-get? operator-penalties operator)))
      (current-reputation (default-to BASE_REPUTATION (map-get? operator-reputation operator)))
      (new-warning-count (+ (get warning-count current-penalties) u1))
      (penalty-amount (if (>= new-warning-count u3) u50000 u0))
      (reputation-penalty (if (>= new-warning-count u2) u20 u10))
      (new-reputation (if (>= current-reputation reputation-penalty) 
                         (- current-reputation reputation-penalty) 
                         MIN_REPUTATION))
      (probation-blocks (if (>= new-warning-count u3) u1008 u0))
    )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    
    (map-set operator-penalties operator {
      warning-count: new-warning-count,
      penalty-amount: (+ (get penalty-amount current-penalties) penalty-amount),
      last-penalty-height: stacks-block-height,
      probation-end: (+ stacks-block-height probation-blocks)
    })
    
    (map-set operator-reputation operator new-reputation)
    
    (ok {
      warning-count: new-warning-count,
      penalty-amount: penalty-amount,
      new-reputation: new-reputation
    })
  )
)

(define-public (reward-quality-operator (operator principal) (bonus-amount uint))
  (let
    (
      (current-reputation (default-to BASE_REPUTATION (map-get? operator-reputation operator)))
      (reputation-bonus u15)
      (new-reputation (if (<= (+ current-reputation reputation-bonus) MAX_REPUTATION)
                         (+ current-reputation reputation-bonus)
                         MAX_REPUTATION))
    )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (>= current-reputation u120) ERR_INSUFFICIENT_REPUTATION)
    
    (map-set operator-reputation operator new-reputation)
    
    (try! (as-contract (stx-transfer? bonus-amount tx-sender operator)))
    (ok new-reputation)
  )
)

(define-public (challenge-network-quality 
  (network-id uint) 
  (challenger-report (string-ascii 100))
  (stake-amount uint)
)
  (let
    (
      (challenger tx-sender)
      (network-operator (map-get? network-operators network-id))
      (current-height stacks-block-height)
    )
    (asserts! (is-some network-operator) ERR_NETWORK_NOT_FOUND)
    (asserts! (>= stake-amount u100000) ERR_INVALID_METRICS)
    
    (try! (stx-transfer? stake-amount challenger (as-contract tx-sender)))
    
    (ok {
      challenge-id: current-height,
      challenger: challenger,
      network-id: network-id,
      stake-amount: stake-amount,
      resolution-deadline: (+ current-height u432)
    })
  )
)

(define-private (calculate-quality-score 
  (uptime uint) 
  (speed uint) 
  (incidents uint)
)
  (let
    (
      (uptime-score (if (>= uptime MIN_UPTIME_PERCENTAGE) 
                       (/ (* uptime u40) u100) 
                       (/ (* uptime u20) u100)))
      (speed-score (if (>= speed MIN_SPEED_MBPS) 
                      u30 
                      (/ (* speed u30) MIN_SPEED_MBPS)))
      (incident-penalty (if (> incidents u5) u20 (* incidents u4)))
      (base-score (+ uptime-score speed-score))
      (final-score (if (>= base-score incident-penalty) 
                      (- base-score incident-penalty) 
                      u0))
    )
    (if (> final-score u100) u100 final-score)
  )
)

(define-private (update-network-quality-history 
  (network-id uint) 
  (uptime uint) 
  (speed uint) 
  (quality-score uint)
)
  (let
    (
      (existing-history (default-to 
        {avg-uptime: u0, avg-speed: u0, total-reports: u0, last-quality-score: u0, reputation-trend: 0}
        (map-get? network-quality-history network-id)))
      (report-count (+ (get total-reports existing-history) u1))
      (new-avg-uptime (/ (+ (* (get avg-uptime existing-history) (get total-reports existing-history)) uptime) report-count))
      (new-avg-speed (/ (+ (* (get avg-speed existing-history) (get total-reports existing-history)) speed) report-count))
      (quality-trend (if (> quality-score (get last-quality-score existing-history)) 1 -1))
    )
    (map-set network-quality-history network-id {
      avg-uptime: new-avg-uptime,
      avg-speed: new-avg-speed,
      total-reports: report-count,
      last-quality-score: quality-score,
      reputation-trend: quality-trend
    })
    true
  )
)

(define-private (update-operator-reputation (operator principal) (quality-score uint))
  (let
    (
      (current-reputation (default-to BASE_REPUTATION (map-get? operator-reputation operator)))
      (reputation-change (if (>= quality-score (var-get quality-threshold))
                            (if (>= quality-score u90) u5 u2)
                            (if (< quality-score u50) (- u0 u8) (- u0 u3))))
      (new-reputation (if (>= reputation-change u0)
                         (if (<= (+ current-reputation reputation-change) MAX_REPUTATION)
                            (+ current-reputation reputation-change)
                            MAX_REPUTATION)
                         (if (>= current-reputation (- u0 reputation-change))
                            (+ current-reputation reputation-change)
                            MIN_REPUTATION)))
    )
    (map-set operator-reputation operator new-reputation)
    new-reputation
  )
)

(define-read-only (get-operator-reputation (operator principal))
  (ok (default-to BASE_REPUTATION (map-get? operator-reputation operator)))
)

(define-read-only (get-network-quality (network-id uint))
  (ok (map-get? network-quality-history network-id))
)

(define-read-only (get-performance-report (report-id uint))
  (ok (map-get? performance-reports report-id))
)

(define-read-only (get-operator-penalties (operator principal))
  (ok (map-get? operator-penalties operator))
)

(define-read-only (get-verification-details (report-id uint) (verifier principal))
  (ok (map-get? report-verifications {report-id: report-id, verifier: verifier}))
)

(define-read-only (calculate-operator-bonus (operator principal))
  (let
    (
      (reputation (default-to BASE_REPUTATION (map-get? operator-reputation operator)))
      (bonus-multiplier (if (>= reputation u150) u150
                           (if (>= reputation u120) u125 u100)))
    )
    (ok bonus-multiplier)
  )
)

(define-read-only (get-network-operator (network-id uint))
  (ok (map-get? network-operators network-id))
)

(define-read-only (is-operator-eligible (operator principal))
  (let
    (
      (reputation (default-to BASE_REPUTATION (map-get? operator-reputation operator)))
      (penalties (default-to {warning-count: u0, penalty-amount: u0, last-penalty-height: u0, probation-end: u0}
                             (map-get? operator-penalties operator)))
      (current-height stacks-block-height)
    )
    (ok (and 
      (>= reputation u80)
      (< current-height (get probation-end penalties))
    ))
  )
)

(define-read-only (get-quality-threshold)
  (ok (var-get quality-threshold))
)

(define-read-only (get-network-performance-summary (network-id uint))
  (let
    (
      (quality-data (map-get? network-quality-history network-id))
      (operator (map-get? network-operators network-id))
    )
    (ok {
      network-id: network-id,
      operator: operator,
      quality-history: quality-data,
      operator-reputation: (if (is-some operator) 
                              (map-get? operator-reputation (unwrap-panic operator))
                              none)
    })
  )
)

(define-public (set-quality-threshold (new-threshold uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (>= new-threshold u50) ERR_INVALID_PERCENTAGE)
    (asserts! (<= new-threshold u100) ERR_INVALID_PERCENTAGE)
    (var-set quality-threshold new-threshold)
    (ok true)
  )
)

(define-read-only (get-operator-performance-stats (operator principal))
  (let
    (
      (reputation (default-to BASE_REPUTATION (map-get? operator-reputation operator)))
      (penalties (default-to {warning-count: u0, penalty-amount: u0, last-penalty-height: u0, probation-end: u0}
                             (map-get? operator-penalties operator)))
      (last-report (map-get? operator-last-report operator))
    )
    (ok {
      reputation: reputation,
      warning-count: (get warning-count penalties),
      total-penalties: (get penalty-amount penalties),
      last-report-height: last-report,
      is-eligible: (>= reputation u80),
      performance-tier: (if (>= reputation u150) "excellent"
                           (if (>= reputation u120) "good"
                              (if (>= reputation u100) "average" "poor")))
    })
  )
)

(define-public (batch-update-operator-reputations (operators (list 10 principal)) (adjustments (list 10 int)))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (is-eq (len operators) (len adjustments)) ERR_INVALID_METRICS)
    
    (fold apply-reputation-adjustment 
          (zip operators adjustments)
          true)
    
    (ok true)
  )
)

(define-private (apply-reputation-adjustment (operator-adjustment {operator: principal, adjustment: int}) (previous bool))
  (let
    (
      (operator (get operator operator-adjustment))
      (adjustment (get adjustment operator-adjustment))
      (current-reputation (default-to BASE_REPUTATION (map-get? operator-reputation operator)))
      (new-reputation (if (>= adjustment 0)
                         (if (<= (+ current-reputation (to-uint adjustment)) MAX_REPUTATION)
                            (+ current-reputation (to-uint adjustment))
                            MAX_REPUTATION)
                         (if (>= current-reputation (to-uint (- 0 adjustment)))
                            (- current-reputation (to-uint (- 0 adjustment)))
                            MIN_REPUTATION)))
    )
    (map-set operator-reputation operator new-reputation)
    true
  )
)

(define-private (zip (list-a (list 10 principal)) (list-b (list 10 int)))
  (map combine-items list-a list-b)
)

(define-private (combine-items (operator principal) (adjustment int))
  {operator: operator, adjustment: adjustment}
)

(define-read-only (get-quality-metrics-summary)
  (ok {
    total-reports: (var-get total-reports),
    quality-threshold: (var-get quality-threshold),
    next-report-id: (var-get next-report-id),
    report-interval-blocks: REPORT_INTERVAL,
    verification-window-blocks: VERIFICATION_WINDOW,
    min-uptime-required: MIN_UPTIME_PERCENTAGE,
    min-speed-required: MIN_SPEED_MBPS
  })
)
