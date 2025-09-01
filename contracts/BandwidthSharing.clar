;; Community Bandwidth Sharing & Credit System
;; Enable rural community members to share bandwidth and earn credits

(define-constant contract-owner tx-sender)
(define-constant err-not-authorized (err u300))
(define-constant err-not-found (err u301))
(define-constant err-invalid-input (err u302))
(define-constant err-provider-exists (err u303))
(define-constant err-insufficient-capacity (err u304))
(define-constant err-insufficient-credits (err u305))
(define-constant err-session-active (err u306))
(define-constant err-session-not-found (err u307))

;; Provider tiers
(define-constant tier-basic u1)
(define-constant tier-premium u2)
(define-constant tier-enterprise u3)

;; Sharing status
(define-constant sharing-available u1)
(define-constant sharing-busy u2)
(define-constant sharing-offline u3)

;; Session status
(define-constant session-active u1)
(define-constant session-completed u2)
(define-constant session-cancelled u3)

;; Data variables
(define-data-var next-provider-id uint u1)
(define-data-var next-session-id uint u1)
(define-data-var base-credit-rate uint u10)   ;; credits per MB shared
(define-data-var peak-hour-multiplier uint u150) ;; 1.5x rate during peak
(define-data-var total-bandwidth-shared uint u0)

;; Bandwidth provider registry
(define-map bandwidth-providers
  { provider-id: uint }
  {
    provider: principal,
    network-id: uint,
    max-capacity-mbps: uint,
    available-capacity-mbps: uint,
    provider-tier: uint,
    sharing-status: uint,
    hourly-rate-credits: uint,
    total-sessions: uint,
    total-bandwidth-shared: uint,
    average-rating: uint,
    registered-at: uint,
    last-active: uint
  }
)

;; User credit balances
(define-map user-credits
  { user: principal }
  {
    earned-credits: uint,
    spent-credits: uint,
    current-balance: uint,
    last-earning: uint,
    last-spending: uint
  }
)

;; Bandwidth sharing sessions
(define-map sharing-sessions
  { session-id: uint }
  {
    provider-id: uint,
    consumer: principal,
    bandwidth-allocated-mbps: uint,
    data-transferred-mb: uint,
    session-start: uint,
    session-end: uint,
    credits-earned: uint,
    status: uint,
    quality-rating: uint
  }
)

;; Peak hour definitions
(define-map peak-hours
  { hour: uint }
  { is-peak: bool }
)

;; Community usage analytics
(define-map network-usage-stats
  { network-id: uint, date: uint }
  {
    total-sessions: uint,
    peak-usage-mbps: uint,
    total-data-shared: uint,
    average-session-duration: uint,
    credits-distributed: uint
  }
)

;; Provider performance tracking
(define-map provider-performance
  { provider: principal }
  {
    uptime-percentage: uint,
    session-success-rate: uint,
    total-earnings: uint,
    reputation-score: uint,
    last-performance-update: uint
  }
)

;; Read-only functions
(define-read-only (get-bandwidth-provider (provider-id uint))
  (map-get? bandwidth-providers { provider-id: provider-id })
)

(define-read-only (get-user-credits (user principal))
  (map-get? user-credits { user: user })
)

(define-read-only (get-sharing-session (session-id uint))
  (map-get? sharing-sessions { session-id: session-id })
)

(define-read-only (get-network-usage (network-id uint) (date uint))
  (map-get? network-usage-stats { network-id: network-id, date: date })
)

(define-read-only (get-provider-performance (provider principal))
  (map-get? provider-performance { provider: provider })
)

(define-read-only (get-sharing-stats)
  {
    total-providers: (var-get next-provider-id),
    total-sessions: (var-get next-session-id),
    total-bandwidth-shared: (var-get total-bandwidth-shared),
    base-credit-rate: (var-get base-credit-rate),
    peak-multiplier: (var-get peak-hour-multiplier)
  }
)

;; Public functions
(define-public (register-bandwidth-provider (network-id uint) (max-capacity-mbps uint) (hourly-rate-credits uint) (provider-tier uint))
  (let 
    ((provider-id (var-get next-provider-id))
     (existing-provider (map-get? bandwidth-providers { provider-id: provider-id })))
    
    (asserts! (is-none existing-provider) err-provider-exists)
    (asserts! (> max-capacity-mbps u0) err-invalid-input)
    (asserts! (and (>= provider-tier u1) (<= provider-tier u3)) err-invalid-input)
    (asserts! (> hourly-rate-credits u0) err-invalid-input)
    
    (map-set bandwidth-providers { provider-id: provider-id }
      {
        provider: tx-sender,
        network-id: network-id,
        max-capacity-mbps: max-capacity-mbps,
        available-capacity-mbps: max-capacity-mbps,
        provider-tier: provider-tier,
        sharing-status: sharing-available,
        hourly-rate-credits: hourly-rate-credits,
        total-sessions: u0,
        total-bandwidth-shared: u0,
        average-rating: u0,
        registered-at: stacks-block-height,
        last-active: stacks-block-height
      })
    
    ;; Initialize user credits
    (map-set user-credits { user: tx-sender }
      {
        earned-credits: u0,
        spent-credits: u0,
        current-balance: u0,
        last-earning: u0,
        last-spending: u0
      })
    
    (var-set next-provider-id (+ provider-id u1))
    (ok provider-id)
  )
)

(define-public (start-bandwidth-session (provider-id uint) (requested-bandwidth-mbps uint) (estimated-duration-hours uint))
  (let 
    ((provider (unwrap! (map-get? bandwidth-providers { provider-id: provider-id }) err-not-found))
     (session-id (var-get next-session-id))
     (current-hour (mod (/ stacks-block-height u6) u24)) ;; Approximate hour of day
     (is-peak (default-to false (get is-peak (map-get? peak-hours { hour: current-hour }))))
     (credit-rate (if is-peak 
                    (/ (* (var-get base-credit-rate) (var-get peak-hour-multiplier)) u100)
                    (var-get base-credit-rate))))
    
    (asserts! (is-eq (get sharing-status provider) sharing-available) err-insufficient-capacity)
    (asserts! (>= (get available-capacity-mbps provider) requested-bandwidth-mbps) err-insufficient-capacity)
    (asserts! (> requested-bandwidth-mbps u0) err-invalid-input)
    
    ;; Create sharing session
    (map-set sharing-sessions { session-id: session-id }
      {
        provider-id: provider-id,
        consumer: tx-sender,
        bandwidth-allocated-mbps: requested-bandwidth-mbps,
        data-transferred-mb: u0,
        session-start: stacks-block-height,
        session-end: u0,
        credits-earned: u0,
        status: session-active,
        quality-rating: u0
      })
    
    ;; Update provider capacity
    (map-set bandwidth-providers { provider-id: provider-id }
      (merge provider {
        available-capacity-mbps: (- (get available-capacity-mbps provider) requested-bandwidth-mbps),
        sharing-status: (if (is-eq (- (get available-capacity-mbps provider) requested-bandwidth-mbps) u0) 
                          sharing-busy 
                          sharing-available),
        last-active: stacks-block-height
      }))
    
    (var-set next-session-id (+ session-id u1))
    (ok session-id)
  )
)

(define-public (complete-bandwidth-session (session-id uint) (data-transferred-mb uint) (quality-rating uint))
  (let 
    ((session (unwrap! (map-get? sharing-sessions { session-id: session-id }) err-session-not-found))
     (provider (unwrap! (map-get? bandwidth-providers { provider-id: (get provider-id session) }) err-not-found))
     (credits-earned (/ (* data-transferred-mb (var-get base-credit-rate)) u100)))
    
    (asserts! (is-eq (get status session) session-active) err-session-not-found)
    (asserts! (or (is-eq tx-sender (get consumer session)) 
                  (is-eq tx-sender (get provider provider))) err-not-authorized)
    (asserts! (and (>= quality-rating u1) (<= quality-rating u5)) err-invalid-input)
    
    ;; Complete the session
    (map-set sharing-sessions { session-id: session-id }
      (merge session {
        data-transferred-mb: data-transferred-mb,
        session-end: stacks-block-height,
        credits-earned: credits-earned,
        status: session-completed,
        quality-rating: quality-rating
      }))
    
    ;; Update provider statistics
    (map-set bandwidth-providers { provider-id: (get provider-id session) }
      (merge provider {
        available-capacity-mbps: (+ (get available-capacity-mbps provider) (get bandwidth-allocated-mbps session)),
        sharing-status: sharing-available,
        total-sessions: (+ (get total-sessions provider) u1),
        total-bandwidth-shared: (+ (get total-bandwidth-shared provider) data-transferred-mb),
        average-rating: (calculate-average-rating (get average-rating provider) quality-rating (get total-sessions provider)),
        last-active: stacks-block-height
      }))
    
    ;; Award credits to provider
    (unwrap! (award-credits (get provider provider) credits-earned) err-invalid-input)
    
    ;; Update global stats
    (var-set total-bandwidth-shared (+ (var-get total-bandwidth-shared) data-transferred-mb))
    
    (ok credits-earned)
  )
)

(define-public (redeem-credits-for-premium (credits-amount uint) (premium-hours uint))
  (let 
    ((user-credit-info (default-to 
       { earned-credits: u0, spent-credits: u0, current-balance: u0, last-earning: u0, last-spending: u0 }
       (map-get? user-credits { user: tx-sender })))
     (credit-cost (* premium-hours u50))) ;; 50 credits per hour of premium access
    
    (asserts! (>= (get current-balance user-credit-info) credit-cost) err-insufficient-credits)
    (asserts! (> premium-hours u0) err-invalid-input)
    
    (map-set user-credits { user: tx-sender }
      (merge user-credit-info {
        spent-credits: (+ (get spent-credits user-credit-info) credit-cost),
        current-balance: (- (get current-balance user-credit-info) credit-cost),
        last-spending: stacks-block-height
      }))
    
    (ok credit-cost)
  )
)

(define-public (update-provider-status (provider-id uint) (new-status uint))
  (let ((provider (unwrap! (map-get? bandwidth-providers { provider-id: provider-id }) err-not-found)))
    (asserts! (is-eq tx-sender (get provider provider)) err-not-authorized)
    (asserts! (and (>= new-status u1) (<= new-status u3)) err-invalid-input)
    
    (map-set bandwidth-providers { provider-id: provider-id }
      (merge provider { 
        sharing-status: new-status,
        last-active: stacks-block-height
      }))
    
    (ok new-status)
  )
)

(define-public (set-peak-hour (hour uint) (is-peak bool))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-not-authorized)
    (asserts! (< hour u24) err-invalid-input)
    
    (map-set peak-hours { hour: hour } { is-peak: is-peak })
    (ok true)
  )
)

;; Private helper functions
(define-private (award-credits (provider principal) (credits uint))
  (let ((user-credit-info (default-to 
          { earned-credits: u0, spent-credits: u0, current-balance: u0, last-earning: u0, last-spending: u0 }
          (map-get? user-credits { user: provider }))))
    
    (map-set user-credits { user: provider }
      (merge user-credit-info {
        earned-credits: (+ (get earned-credits user-credit-info) credits),
        current-balance: (+ (get current-balance user-credit-info) credits),
        last-earning: stacks-block-height
      }))
    
    (ok true)
  )
)

(define-private (calculate-average-rating (current-avg uint) (new-rating uint) (session-count uint))
  (if (is-eq session-count u0)
    new-rating
    (/ (+ (* current-avg session-count) new-rating) (+ session-count u1)))
)
