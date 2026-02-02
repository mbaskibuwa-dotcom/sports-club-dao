;; Sports Club DAO - Decentralized Sports Team Governance
;; Fans collectively own and govern local sports teams

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-member (err u101))
(define-constant err-already-member (err u102))
(define-constant err-insufficient-balance (err u103))
(define-constant err-invalid-amount (err u104))
(define-constant err-proposal-not-found (err u105))
(define-constant err-already-voted (err u106))
(define-constant err-voting-closed (err u107))
(define-constant err-proposal-not-passed (err u108))
(define-constant err-already-executed (err u109))
(define-constant err-invalid-proposal (err u110))
(define-constant err-quorum-not-met (err u111))
(define-constant err-transfer-failed (err u112))
(define-constant err-invalid-recipient (err u113))

;; Token configuration
(define-constant token-decimals u6)
(define-constant initial-supply u1000000000000)

;; Governance parameters
(define-constant quorum-percentage u30)
(define-constant approval-threshold u50)
(define-constant min-voting-period u144) ;; ~1 day in blocks
(define-constant max-voting-period u1008) ;; ~1 week in blocks

;; Data Variables
(define-data-var total-token-supply uint initial-supply)
(define-data-var treasury-balance uint u0)
(define-data-var proposal-counter uint u0)
(define-data-var member-counter uint u0)
(define-data-var total-matches-played uint u0)
(define-data-var total-wins uint u0)
(define-data-var total-losses uint u0)
(define-data-var total-draws uint u0)

;; Data Maps
(define-map token-balances principal uint)
(define-map members principal {
    member-id: uint,
    join-block: uint,
    total-votes-cast: uint,
    reputation-score: uint,
    is-active: bool
})

(define-map proposals uint {
    proposer: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    start-block: uint,
    end-block: uint,
    votes-for: uint,
    votes-against: uint,
    total-votes: uint,
    executed: bool,
    passed: bool,
    proposal-type: (string-ascii 50)
})

(define-map votes {proposal-id: uint, voter: principal} {
    vote-weight: uint,
    vote-for: bool,
    vote-block: uint
})

(define-map match-results uint {
    match-date: uint,
    opponent: (string-ascii 100),
    score-for: uint,
    score-against: uint,
    result: (string-ascii 10),
    season: uint
})

;; Initialize contract owner balance
(map-set token-balances contract-owner initial-supply)

;; Token Management Functions
(define-public (mint-tokens (recipient principal) (amount uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (> amount u0) err-invalid-amount)
        (let ((current-balance (default-to u0 (map-get? token-balances recipient))))
            (map-set token-balances recipient (+ current-balance amount))
            (var-set total-token-supply (+ (var-get total-token-supply) amount))
            (ok true)
        )
    )
)

(define-public (transfer-tokens (recipient principal) (amount uint))
    (let (
        (sender-balance (default-to u0 (map-get? token-balances tx-sender)))
        (recipient-balance (default-to u0 (map-get? token-balances recipient)))
    )
        (asserts! (> amount u0) err-invalid-amount)
        (asserts! (>= sender-balance amount) err-insufficient-balance)
        (asserts! (not (is-eq tx-sender recipient)) err-invalid-recipient)
        (map-set token-balances tx-sender (- sender-balance amount))
        (map-set token-balances recipient (+ recipient-balance amount))
        (ok true)
    )
)

(define-public (burn-tokens (amount uint))
    (let ((sender-balance (default-to u0 (map-get? token-balances tx-sender))))
        (asserts! (> amount u0) err-invalid-amount)
        (asserts! (>= sender-balance amount) err-insufficient-balance)
        (map-set token-balances tx-sender (- sender-balance amount))
        (var-set total-token-supply (- (var-get total-token-supply) amount))
        (ok true)
    )
)

;; Membership Management Functions
(define-public (register-member)
    (let ((member-exists (map-get? members tx-sender)))
        (asserts! (is-none member-exists) err-already-member)
        (let ((new-member-id (+ (var-get member-counter) u1)))
            (map-set members tx-sender {
                member-id: new-member-id,
                join-block: stacks-block-height,
                total-votes-cast: u0,
                reputation-score: u100,
                is-active: true
            })
            (var-set member-counter new-member-id)
            (ok new-member-id)
        )
    )
)

(define-public (update-member-status (member principal) (active bool))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (let ((member-data (unwrap! (map-get? members member) err-not-member)))
            (map-set members member (merge member-data {is-active: active}))
            (ok true)
        )
    )
)

;; Governance Functions
(define-public (create-proposal 
    (title (string-ascii 100)) 
    (description (string-ascii 500))
    (voting-period uint)
    (proposal-type (string-ascii 50))
)
    (let (
        (member-data (unwrap! (map-get? members tx-sender) err-not-member))
        (token-balance (default-to u0 (map-get? token-balances tx-sender)))
        (new-proposal-id (+ (var-get proposal-counter) u1))
    )
        (asserts! (get is-active member-data) err-not-member)
        (asserts! (> token-balance u0) err-insufficient-balance)
        (asserts! (and (>= voting-period min-voting-period) (<= voting-period max-voting-period)) err-invalid-proposal)
        (map-set proposals new-proposal-id {
            proposer: tx-sender,
            title: title,
            description: description,
            start-block: stacks-block-height,
            end-block: (+ stacks-block-height voting-period),
            votes-for: u0,
            votes-against: u0,
            total-votes: u0,
            executed: false,
            passed: false,
            proposal-type: proposal-type
        })
        (var-set proposal-counter new-proposal-id)
        (ok new-proposal-id)
    )
)

(define-public (vote-on-proposal (proposal-id uint) (vote-for bool))
    (let (
        (proposal (unwrap! (map-get? proposals proposal-id) err-proposal-not-found))
        (member-data (unwrap! (map-get? members tx-sender) err-not-member))
        (voter-balance (default-to u0 (map-get? token-balances tx-sender)))
        (existing-vote (map-get? votes {proposal-id: proposal-id, voter: tx-sender}))
    )
        (asserts! (get is-active member-data) err-not-member)
        (asserts! (is-none existing-vote) err-already-voted)
        (asserts! (< stacks-block-height (get end-block proposal)) err-voting-closed)
        (asserts! (> voter-balance u0) err-insufficient-balance)
        
        (map-set votes {proposal-id: proposal-id, voter: tx-sender} {
            vote-weight: voter-balance,
            vote-for: vote-for,
            vote-block: stacks-block-height
        })
        
        (let (
            (updated-votes-for (if vote-for (+ (get votes-for proposal) voter-balance) (get votes-for proposal)))
            (updated-votes-against (if vote-for (get votes-against proposal) (+ (get votes-against proposal) voter-balance)))
            (updated-total (+ (get total-votes proposal) voter-balance))
        )
            (map-set proposals proposal-id (merge proposal {
                votes-for: updated-votes-for,
                votes-against: updated-votes-against,
                total-votes: updated-total
            }))
            
            (map-set members tx-sender (merge member-data {
                total-votes-cast: (+ (get total-votes-cast member-data) u1),
                reputation-score: (+ (get reputation-score member-data) u10)
            }))
            (ok true)
        )
    )
)

(define-public (execute-proposal (proposal-id uint))
    (let (
        (proposal (unwrap! (map-get? proposals proposal-id) err-proposal-not-found))
        (total-supply (var-get total-token-supply))
        (quorum-required (/ (* total-supply quorum-percentage) u100))
        (approval-required (/ (* (get total-votes proposal) approval-threshold) u100))
    )
        (asserts! (>= stacks-block-height (get end-block proposal)) err-voting-closed)
        (asserts! (not (get executed proposal)) err-already-executed)
        (asserts! (>= (get total-votes proposal) quorum-required) err-quorum-not-met)
        
        (let ((passed (>= (get votes-for proposal) approval-required)))
            (map-set proposals proposal-id (merge proposal {
                executed: true,
                passed: passed
            }))
            (ok passed)
        )
    )
)

;; Treasury Management Functions
(define-public (contribute-to-treasury (amount uint))
    (begin
        (asserts! (> amount u0) err-invalid-amount)
        (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
        (var-set treasury-balance (+ (var-get treasury-balance) amount))
        (ok true)
    )
)

(define-public (withdraw-from-treasury (amount uint) (recipient principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (> amount u0) err-invalid-amount)
        (asserts! (<= amount (var-get treasury-balance)) err-insufficient-balance)
        (try! (as-contract (stx-transfer? amount tx-sender recipient)))
        (var-set treasury-balance (- (var-get treasury-balance) amount))
        (ok true)
    )
)

;; Team Operations Functions
(define-public (record-match-result 
    (opponent (string-ascii 100))
    (score-for uint)
    (score-against uint)
    (season uint)
)
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (let (
            (match-id (+ (var-get total-matches-played) u1))
            (result (if (> score-for score-against) "win" 
                       (if (< score-for score-against) "loss" "draw")))
        )
            (map-set match-results match-id {
                match-date: stacks-block-height,
                opponent: opponent,
                score-for: score-for,
                score-against: score-against,
                result: result,
                season: season
            })
            (var-set total-matches-played match-id)
            (if (is-eq result "win")
                (var-set total-wins (+ (var-get total-wins) u1))
                (if (is-eq result "loss")
                    (var-set total-losses (+ (var-get total-losses) u1))
                    (var-set total-draws (+ (var-get total-draws) u1))
                )
            )
            (ok match-id)
        )
    )
)

;; Read-Only Functions
(define-read-only (get-token-balance (account principal))
    (ok (default-to u0 (map-get? token-balances account)))
)

(define-read-only (get-total-supply)
    (ok (var-get total-token-supply))
)

(define-read-only (get-treasury-balance)
    (ok (var-get treasury-balance))
)

(define-read-only (get-member-info (member principal))
    (ok (map-get? members member))
)

(define-read-only (get-proposal-details (proposal-id uint))
    (ok (map-get? proposals proposal-id))
)

(define-read-only (get-vote-info (proposal-id uint) (voter principal))
    (ok (map-get? votes {proposal-id: proposal-id, voter: voter}))
)

(define-read-only (get-match-result (match-id uint))
    (ok (map-get? match-results match-id))
)

(define-read-only (get-team-statistics)
    (ok {
        total-matches: (var-get total-matches-played),
        wins: (var-get total-wins),
        losses: (var-get total-losses),
        draws: (var-get total-draws),
        win-rate: (if (> (var-get total-matches-played) u0)
                     (/ (* (var-get total-wins) u100) (var-get total-matches-played))
                     u0)
    })
)

(define-read-only (check-voting-power (account principal))
    (let (
        (token-balance (default-to u0 (map-get? token-balances account)))
        (total-supply (var-get total-token-supply))
    )
        (ok (if (> total-supply u0)
               (/ (* token-balance u10000) total-supply)
               u0))
    )
)

(define-read-only (get-proposal-status (proposal-id uint))
    (let ((proposal (map-get? proposals proposal-id)))
        (ok (if (is-some proposal)
            (let ((p (unwrap-panic proposal)))
                {
                    is-active: (< stacks-block-height (get end-block p)),
                    is-executed: (get executed p),
                    is-passed: (get passed p),
                    votes-for: (get votes-for p),
                    votes-against: (get votes-against p),
                    total-votes: (get total-votes p)
                }
            )
            {
                is-active: false,
                is-executed: false,
                is-passed: false,
                votes-for: u0,
                votes-against: u0,
                total-votes: u0
            }
        ))
    )
)

(define-read-only (get-member-count)
    (ok (var-get member-counter))
)

(define-read-only (get-proposal-count)
    (ok (var-get proposal-counter))
)

;; title: sports-club-dao
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

