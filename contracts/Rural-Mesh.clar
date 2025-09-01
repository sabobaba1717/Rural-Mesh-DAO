(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_INSUFFICIENT_FUNDS (err u101))
(define-constant ERR_PROPOSAL_NOT_FOUND (err u102))
(define-constant ERR_ALREADY_VOTED (err u103))
(define-constant ERR_VOTING_ENDED (err u104))
(define-constant ERR_PROPOSAL_NOT_PASSED (err u105))
(define-constant ERR_NETWORK_NOT_FOUND (err u106))
(define-constant ERR_ALREADY_MEMBER (err u107))
(define-constant ERR_NOT_MEMBER (err u108))
(define-constant ERR_INVALID_AMOUNT (err u109))
(define-constant ERR_NETWORK_ALREADY_EXISTS (err u110))

(define-data-var next-proposal-id uint u1)
(define-data-var next-network-id uint u1)
(define-data-var total-members uint u0)
(define-data-var treasury-balance uint u0)
(define-data-var voting-period uint u1008)

(define-map members principal uint)
(define-map member-tokens principal uint)
(define-map proposals 
  uint 
  {
    proposer: principal,
    title: (string-ascii 50),
    description: (string-ascii 200),
    funding-amount: uint,
    target-network: (string-ascii 30),
    start-height: uint,
    end-height: uint,
    yes-votes: uint,
    no-votes: uint,
    executed: bool,
    passed: bool
  }
)

(define-map proposal-votes {proposal-id: uint, voter: principal} bool)

(define-map mesh-networks
  uint
  {
    name: (string-ascii 30),
    location: (string-ascii 50),
    operator: principal,
    funding-received: uint,
    status: (string-ascii 20),
    created-height: uint,
    last-update: uint
  }
)

(define-map network-operators principal uint)
(define-map operator-rewards principal uint)

(define-public (join-dao (stake-amount uint))
  (let 
    (
      (caller tx-sender)
      (current-tokens (default-to u0 (map-get? member-tokens caller)))
    )
    (asserts! (> stake-amount u0) ERR_INVALID_AMOUNT)
    (asserts! (is-none (map-get? members caller)) ERR_ALREADY_MEMBER)
    
    (try! (stx-transfer? stake-amount caller (as-contract tx-sender)))
    
    (map-set members caller (+ (unwrap-panic (get-stacks-block-info? time u0)) u1))
    (map-set member-tokens caller (+ current-tokens stake-amount))
    (var-set total-members (+ (var-get total-members) u1))
    (var-set treasury-balance (+ (var-get treasury-balance) stake-amount))
    
    (ok true)
  )
)

(define-public (create-proposal 
  (title (string-ascii 50))
  (description (string-ascii 200))
  (funding-amount uint)
  (target-network (string-ascii 30))
)
  (let 
    (
      (proposal-id (var-get next-proposal-id))
      (current-height stacks-block-height)
    )
    (asserts! (is-some (map-get? members tx-sender)) ERR_NOT_MEMBER)
    (asserts! (> funding-amount u0) ERR_INVALID_AMOUNT)
    (asserts! (<= funding-amount (var-get treasury-balance)) ERR_INSUFFICIENT_FUNDS)
    
    (map-set proposals proposal-id {
      proposer: tx-sender,
      title: title,
      description: description,
      funding-amount: funding-amount,
      target-network: target-network,
      start-height: current-height,
      end-height: (+ current-height (var-get voting-period)),
      yes-votes: u0,
      no-votes: u0,
      executed: false,
      passed: false
    })
    
    (var-set next-proposal-id (+ proposal-id u1))
    (ok proposal-id)
  )
)

(define-public (vote-on-proposal (proposal-id uint) (support bool))
  (let 
    (
      (proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
      (voter tx-sender)
      (current-height stacks-block-height)
      (voter-tokens (default-to u0 (map-get? member-tokens voter)))
    )
    (asserts! (is-some (map-get? members voter)) ERR_NOT_MEMBER)
    (asserts! (< current-height (get end-height proposal)) ERR_VOTING_ENDED)
    (asserts! (is-none (map-get? proposal-votes {proposal-id: proposal-id, voter: voter})) ERR_ALREADY_VOTED)
    
    (map-set proposal-votes {proposal-id: proposal-id, voter: voter} support)
    
    (if support
      (map-set proposals proposal-id 
        (merge proposal {yes-votes: (+ (get yes-votes proposal) voter-tokens)}))
      (map-set proposals proposal-id 
        (merge proposal {no-votes: (+ (get no-votes proposal) voter-tokens)}))
    )
    
    (ok true)
  )
)

(define-public (execute-proposal (proposal-id uint))
  (let 
    (
      (proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
      (current-height stacks-block-height)
      (total-votes (+ (get yes-votes proposal) (get no-votes proposal)))
      (passed (and (> total-votes u0) (>= (get yes-votes proposal) (get no-votes proposal))))
    )
    (asserts! (>= current-height (get end-height proposal)) ERR_VOTING_ENDED)
    (asserts! (not (get executed proposal)) ERR_PROPOSAL_NOT_PASSED)
    
    (map-set proposals proposal-id (merge proposal {executed: true, passed: passed}))
    
    (if passed
      (begin
        (var-set treasury-balance (- (var-get treasury-balance) (get funding-amount proposal)))
        (ok true)
      )
      (ok false)
    )
  )
)

(define-public (register-network 
  (name (string-ascii 30))
  (location (string-ascii 50))
  (proposal-id uint)
)
  (let 
    (
      (network-id (var-get next-network-id))
      (proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
      (current-height stacks-block-height)
    )
    (asserts! (get executed proposal) ERR_PROPOSAL_NOT_PASSED)
    (asserts! (get passed proposal) ERR_PROPOSAL_NOT_PASSED)
    (asserts! (is-eq (get proposer proposal) tx-sender) ERR_UNAUTHORIZED)
    
    (map-set mesh-networks network-id {
      name: name,
      location: location,
      operator: tx-sender,
      funding-received: (get funding-amount proposal),
      status: "planning",
      created-height: current-height,
      last-update: current-height
    })
    
    (map-set network-operators tx-sender network-id)
    (var-set next-network-id (+ network-id u1))
    
    (try! (as-contract (stx-transfer? (get funding-amount proposal) tx-sender tx-sender)))
    (ok network-id)
  )
)

(define-public (update-network-status (network-id uint) (new-status (string-ascii 20)))
  (let 
    (
      (network (unwrap! (map-get? mesh-networks network-id) ERR_NETWORK_NOT_FOUND))
      (current-height stacks-block-height)
    )
    (asserts! (is-eq (get operator network) tx-sender) ERR_UNAUTHORIZED)
    
    (map-set mesh-networks network-id 
      (merge network {
        status: new-status,
        last-update: current-height
      })
    )
    
    (ok true)
  )
)

(define-public (distribute-rewards (network-id uint) (reward-amount uint))
  (let 
    (
      (network (unwrap! (map-get? mesh-networks network-id) ERR_NETWORK_NOT_FOUND))
      (operator (get operator network))
      (current-rewards (default-to u0 (map-get? operator-rewards operator)))
    )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (> reward-amount u0) ERR_INVALID_AMOUNT)
    (asserts! (>= (var-get treasury-balance) reward-amount) ERR_INSUFFICIENT_FUNDS)
    
    (map-set operator-rewards operator (+ current-rewards reward-amount))
    (var-set treasury-balance (- (var-get treasury-balance) reward-amount))
    
    (try! (as-contract (stx-transfer? reward-amount tx-sender operator)))
    (ok true)
  )
)

(define-public (claim-rewards)
  (let 
    (
      (claimer tx-sender)
      (rewards (default-to u0 (map-get? operator-rewards claimer)))
    )
    (asserts! (> rewards u0) ERR_INSUFFICIENT_FUNDS)
    
    (map-delete operator-rewards claimer)
    (try! (as-contract (stx-transfer? rewards tx-sender claimer)))
    
    (ok rewards)
  )
)

(define-public (leave-dao)
  (let 
    (
      (member tx-sender)
      (member-stake (default-to u0 (map-get? member-tokens member)))
      (refund-amount (/ (* member-stake u90) u100))
    )
    (asserts! (is-some (map-get? members member)) ERR_NOT_MEMBER)
    (asserts! (>= (var-get treasury-balance) refund-amount) ERR_INSUFFICIENT_FUNDS)
    
    (map-delete members member)
    (map-delete member-tokens member)
    (var-set total-members (- (var-get total-members) u1))
    (var-set treasury-balance (- (var-get treasury-balance) refund-amount))
    
    (try! (as-contract (stx-transfer? refund-amount tx-sender member)))
    (ok refund-amount)
  )
)

(define-read-only (get-member-info (member principal))
  (ok {
    joined-height: (map-get? members member),
    tokens: (default-to u0 (map-get? member-tokens member))
  })
)

(define-read-only (get-proposal-info (proposal-id uint))
  (map-get? proposals proposal-id)
)

(define-read-only (get-network-info (network-id uint))
  (map-get? mesh-networks network-id)
)

(define-read-only (get-dao-stats)
  (ok {
    total-members: (var-get total-members),
    treasury-balance: (var-get treasury-balance),
    next-proposal-id: (var-get next-proposal-id),
    next-network-id: (var-get next-network-id),
    voting-period: (var-get voting-period)
  })
)

(define-read-only (get-operator-rewards (operator principal))
  (default-to u0 (map-get? operator-rewards operator))
)

(define-read-only (has-voted (proposal-id uint) (voter principal))
  (is-some (map-get? proposal-votes {proposal-id: proposal-id, voter: voter}))
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? proposal-votes {proposal-id: proposal-id, voter: voter})
)

(define-public (set-voting-period (new-period uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (var-set voting-period new-period)
    (ok true)
  )
)
