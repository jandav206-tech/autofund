;; Autonomous AI Treasury - AutoFund
;; A sophisticated DAO treasury management system with predictive fund allocation
;; and autonomous decision-making capabilities for optimal resource distribution.

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u1001))
(define-constant ERR_INSUFFICIENT_FUNDS (err u1002))
(define-constant ERR_INVALID_AMOUNT (err u1003))
(define-constant ERR_PROPOSAL_NOT_FOUND (err u1004))
(define-constant ERR_PROPOSAL_EXPIRED (err u1005))
(define-constant ERR_ALREADY_VOTED (err u1006))
(define-constant ERR_INVALID_THRESHOLD (err u1007))
(define-constant ERR_STRATEGY_NOT_FOUND (err u1008))
(define-constant ERR_PREDICTION_FAILED (err u1009))
(define-constant ERR_ALLOCATION_FAILED (err u1010))

;; Proposal status constants
(define-constant PROPOSAL_PENDING u0)
(define-constant PROPOSAL_ACTIVE u1)
(define-constant PROPOSAL_EXECUTED u2)
(define-constant PROPOSAL_REJECTED u3)

;; Strategy types
(define-constant STRATEGY_CONSERVATIVE u0)
(define-constant STRATEGY_BALANCED u1)
(define-constant STRATEGY_AGGRESSIVE u2)
(define-constant STRATEGY_PREDICTIVE u3)

;; Data Variables
(define-data-var total-treasury-balance uint u0)
(define-data-var governance-threshold uint u51) ;; 51% majority
(define-data-var proposal-counter uint u0)
(define-data-var treasury-manager principal CONTRACT_OWNER)
(define-data-var emergency-pause bool false)
(define-data-var min-proposal-stake uint u1000000) ;; 1 STX minimum stake
(define-data-var prediction-accuracy uint u75) ;; 75% base accuracy
(define-data-var auto-allocation-enabled bool true)

;; Data Maps
(define-map treasury-members principal {
    stake: uint,
    voting-power: uint,
    joined-at: uint,
    reputation: uint,
    total-contributions: uint
})

(define-map funding-proposals uint {
    proposer: principal,
    recipient: principal,
    amount: uint,
    description: (string-ascii 500),
    status: uint,
    votes-for: uint,
    votes-against: uint,
    created-at: uint,
    expires-at: uint,
    execution-threshold: uint,
    category: (string-ascii 50)
})

(define-map member-votes { proposal-id: uint, voter: principal } {
    vote: bool,
    voting-power: uint,
    timestamp: uint
})

(define-map allocation-strategies uint {
    name: (string-ascii 100),
    risk-level: uint,
    expected-return: uint,
    allocation-percentage: uint,
    historical-performance: uint,
    active: bool
})

(define-map treasury-allocations principal {
    allocated-amount: uint,
    strategy-type: uint,
    allocation-date: uint,
    expected-return: uint,
    actual-return: uint
})

(define-map predictive-models uint {
    model-name: (string-ascii 100),
    accuracy-score: uint,
    prediction-type: (string-ascii 50),
    last-update: uint,
    confidence-level: uint
})

;; Public Functions

;; Treasury Management Functions
(define-public (deposit-funds (amount uint))
    (begin
        (asserts! (> amount u0) ERR_INVALID_AMOUNT)
        (asserts! (not (var-get emergency-pause)) ERR_UNAUTHORIZED)
        (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
        (var-set total-treasury-balance (+ (var-get total-treasury-balance) amount))
        (map-set treasury-members tx-sender {
            stake: (+ (default-to u0 (get stake (map-get? treasury-members tx-sender))) amount),
            voting-power: (calculate-voting-power tx-sender amount),
            joined-at: (default-to stacks-block-height (get joined-at (map-get? treasury-members tx-sender))),
            reputation: (+ (default-to u0 (get reputation (map-get? treasury-members tx-sender))) u1),
            total-contributions: (+ (default-to u0 (get total-contributions (map-get? treasury-members tx-sender))) amount)
        })
        (ok amount)
    )
)

(define-public (create-funding-proposal 
    (recipient principal)
    (amount uint)
    (description (string-ascii 500))
    (category (string-ascii 50))
    (duration uint)
)
    (let (
        (proposal-id (+ (var-get proposal-counter) u1))
        (member-stake (default-to u0 (get stake (map-get? treasury-members tx-sender))))
    )
        (asserts! (>= member-stake (var-get min-proposal-stake)) ERR_UNAUTHORIZED)
        (asserts! (> amount u0) ERR_INVALID_AMOUNT)
        (asserts! (<= amount (var-get total-treasury-balance)) ERR_INSUFFICIENT_FUNDS)
        (asserts! (not (var-get emergency-pause)) ERR_UNAUTHORIZED)
        
        (map-set funding-proposals proposal-id {
            proposer: tx-sender,
            recipient: recipient,
            amount: amount,
            description: description,
            status: PROPOSAL_ACTIVE,
            votes-for: u0,
            votes-against: u0,
            created-at: stacks-block-height,
            expires-at: (+ stacks-block-height duration),
            execution-threshold: (var-get governance-threshold),
            category: category
        })
        
        (var-set proposal-counter proposal-id)
        (ok proposal-id)
    )
)

(define-public (vote-on-proposal (proposal-id uint) (vote bool))
    (let (
        (proposal (unwrap! (map-get? funding-proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
        (member (unwrap! (map-get? treasury-members tx-sender) ERR_UNAUTHORIZED))
        (voting-power (get voting-power member))
    )
        (asserts! (is-eq (get status proposal) PROPOSAL_ACTIVE) ERR_PROPOSAL_EXPIRED)
        (asserts! (< stacks-block-height (get expires-at proposal)) ERR_PROPOSAL_EXPIRED)
        (asserts! (is-none (map-get? member-votes { proposal-id: proposal-id, voter: tx-sender })) ERR_ALREADY_VOTED)
        
        (map-set member-votes { proposal-id: proposal-id, voter: tx-sender } {
            vote: vote,
            voting-power: voting-power,
            timestamp: stacks-block-height
        })
        
        (if vote
            (map-set funding-proposals proposal-id 
                (merge proposal { votes-for: (+ (get votes-for proposal) voting-power) }))
            (map-set funding-proposals proposal-id 
                (merge proposal { votes-against: (+ (get votes-against proposal) voting-power) }))
        )
        
        (ok vote)
    )
)

(define-public (execute-proposal (proposal-id uint))
    (let (
        (proposal (unwrap! (map-get? funding-proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
        (total-votes (+ (get votes-for proposal) (get votes-against proposal)))
        (approval-rate (if (> total-votes u0) (/ (* (get votes-for proposal) u100) total-votes) u0))
    )
        (asserts! (is-eq (get status proposal) PROPOSAL_ACTIVE) ERR_PROPOSAL_EXPIRED)
        (asserts! (>= approval-rate (get execution-threshold proposal)) ERR_UNAUTHORIZED)
        (asserts! (<= (get amount proposal) (var-get total-treasury-balance)) ERR_INSUFFICIENT_FUNDS)
        
        (try! (as-contract (stx-transfer? (get amount proposal) tx-sender (get recipient proposal))))
        (var-set total-treasury-balance (- (var-get total-treasury-balance) (get amount proposal)))
        
        (map-set funding-proposals proposal-id (merge proposal { status: PROPOSAL_EXECUTED }))
        (ok (get amount proposal))
    )
)

;; AI Predictive Functions
(define-public (create-allocation-strategy 
    (strategy-name (string-ascii 100))
    (risk-level uint)
    (expected-return uint)
    (allocation-percentage uint)
)
    (let ((strategy-id (+ (var-get proposal-counter) u1)))
        (asserts! (is-eq tx-sender (var-get treasury-manager)) ERR_UNAUTHORIZED)
        (asserts! (<= risk-level u100) ERR_INVALID_AMOUNT)
        (asserts! (<= allocation-percentage u100) ERR_INVALID_AMOUNT)
        
        (map-set allocation-strategies strategy-id {
            name: strategy-name,
            risk-level: risk-level,
            expected-return: expected-return,
            allocation-percentage: allocation-percentage,
            historical-performance: u0,
            active: true
        })
        
        (ok strategy-id)
    )
)

(define-public (execute-predictive-allocation (strategy-id uint) (amount uint))
    (let (
        (strategy (unwrap! (map-get? allocation-strategies strategy-id) ERR_STRATEGY_NOT_FOUND))
        (prediction-confidence (var-get prediction-accuracy))
    )
        (asserts! (var-get auto-allocation-enabled) ERR_UNAUTHORIZED)
        (asserts! (get active strategy) ERR_STRATEGY_NOT_FOUND)
        (asserts! (<= amount (var-get total-treasury-balance)) ERR_INSUFFICIENT_FUNDS)
        (asserts! (>= prediction-confidence u70) ERR_PREDICTION_FAILED)
        
        (map-set treasury-allocations tx-sender {
            allocated-amount: amount,
            strategy-type: strategy-id,
            allocation-date: stacks-block-height,
            expected-return: (get expected-return strategy),
            actual-return: u0
        })
        
        (var-set total-treasury-balance (- (var-get total-treasury-balance) amount))
        (ok amount)
    )
)

;; Governance Functions
(define-public (update-governance-threshold (new-threshold uint))
    (begin
        (asserts! (is-eq tx-sender (var-get treasury-manager)) ERR_UNAUTHORIZED)
        (asserts! (<= new-threshold u100) ERR_INVALID_THRESHOLD)
        (asserts! (>= new-threshold u1) ERR_INVALID_THRESHOLD)
        (var-set governance-threshold new-threshold)
        (ok new-threshold)
    )
)

(define-public (toggle-emergency-pause)
    (begin
        (asserts! (is-eq tx-sender (var-get treasury-manager)) ERR_UNAUTHORIZED)
        (var-set emergency-pause (not (var-get emergency-pause)))
        (ok (var-get emergency-pause))
    )
)

(define-public (update-prediction-accuracy (new-accuracy uint))
    (begin
        (asserts! (is-eq tx-sender (var-get treasury-manager)) ERR_UNAUTHORIZED)
        (asserts! (<= new-accuracy u100) ERR_INVALID_AMOUNT)
        (var-set prediction-accuracy new-accuracy)
        (ok new-accuracy)
    )
)

;; Read-only Functions
(define-read-only (get-treasury-balance)
    (var-get total-treasury-balance)
)

(define-read-only (get-member-info (member principal))
    (map-get? treasury-members member)
)

(define-read-only (get-proposal (proposal-id uint))
    (map-get? funding-proposals proposal-id)
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
    (map-get? member-votes { proposal-id: proposal-id, voter: voter })
)

(define-read-only (get-allocation-strategy (strategy-id uint))
    (map-get? allocation-strategies strategy-id)
)

(define-read-only (get-treasury-allocation (member principal))
    (map-get? treasury-allocations member)
)

(define-read-only (get-governance-threshold)
    (var-get governance-threshold)
)

(define-read-only (get-prediction-accuracy)
    (var-get prediction-accuracy)
)

(define-read-only (is-emergency-paused)
    (var-get emergency-pause)
)

;; Private Functions
(define-private (calculate-voting-power (member principal) (stake-amount uint))
    (let (
        (current-stake (default-to u0 (get stake (map-get? treasury-members member))))
        (total-stake (+ current-stake stake-amount))
        (reputation (default-to u1 (get reputation (map-get? treasury-members member))))
    )
        (/ (* total-stake reputation) u100)
    )
)

(define-private (calculate-risk-score (strategy-id uint))
    (let ((strategy (map-get? allocation-strategies strategy-id)))
        (match strategy
            some-strategy (get risk-level some-strategy)
            u100
        )
    )
)

