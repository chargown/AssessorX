;; AssessorX
;; Empowers citizens to challenge property valuations and shape local tax
;; policy through decentralized petitions on the Stacks blockchain.
;;
;; Core features:
;;   - Property registration with assessor-assigned valuations
;;   - Citizen valuation challenges with evidence hashes
;;   - Community petitions for local tax policy changes
;;   - Stake-weighted voting on challenges and petitions
;;   - Configurable governance parameters

;; ---------------------------------------------------------------------------
;; Constants
;; ---------------------------------------------------------------------------

(define-constant CONTRACT-OWNER tx-sender)

;; Error codes
(define-constant ERR-NOT-AUTHORIZED         (err u100))
(define-constant ERR-PROPERTY-EXISTS        (err u101))
(define-constant ERR-PROPERTY-NOT-FOUND     (err u102))
(define-constant ERR-CHALLENGE-EXISTS       (err u103))
(define-constant ERR-CHALLENGE-NOT-FOUND    (err u104))
(define-constant ERR-PETITION-NOT-FOUND     (err u105))
(define-constant ERR-ALREADY-VOTED          (err u106))
(define-constant ERR-VOTING-CLOSED          (err u107))
(define-constant ERR-VOTING-OPEN            (err u108))
(define-constant ERR-INVALID-AMOUNT         (err u109))
(define-constant ERR-INSUFFICIENT-STAKE     (err u110))
(define-constant ERR-CHALLENGE-CLOSED       (err u111))
(define-constant ERR-PETITION-CLOSED        (err u112))
(define-constant ERR-INVALID-STATUS         (err u113))
(define-constant ERR-SELF-CHALLENGE         (err u114))
(define-constant ERR-NOT-OWNER              (err u115))
(define-constant ERR-ALREADY-FINALIZED      (err u116))
(define-constant ERR-ZERO-VALUATION         (err u117))

;; Challenge status values
(define-constant STATUS-PENDING   u0)
(define-constant STATUS-ACTIVE    u1)
(define-constant STATUS-ACCEPTED  u2)
(define-constant STATUS-REJECTED  u3)
(define-constant STATUS-WITHDRAWN u4)

;; Petition status values
(define-constant PETITION-ACTIVE   u0)
(define-constant PETITION-PASSED   u1)
(define-constant PETITION-FAILED   u2)
(define-constant PETITION-CANCELED u3)

;; Governance defaults (adjustable by contract owner)
(define-constant DEFAULT-VOTING-PERIOD      u1440)   ;; ~10 days in Stacks blocks
(define-constant DEFAULT-MIN-STAKE          u1000000) ;; 1 STX in micro-STX
(define-constant DEFAULT-QUORUM-THRESHOLD   u10)     ;; 10% of registered citizens
(define-constant DEFAULT-APPROVAL-THRESHOLD u51)     ;; 51% majority to pass

;; ---------------------------------------------------------------------------
;; Data Variables
;; ---------------------------------------------------------------------------

(define-data-var next-property-id   uint u1)
(define-data-var next-challenge-id  uint u1)
(define-data-var next-petition-id   uint u1)

(define-data-var voting-period      uint DEFAULT-VOTING-PERIOD)
(define-data-var min-stake          uint DEFAULT-MIN-STAKE)
(define-data-var quorum-threshold   uint DEFAULT-QUORUM-THRESHOLD)
(define-data-var approval-threshold uint DEFAULT-APPROVAL-THRESHOLD)

(define-data-var total-registered-citizens uint u0)

;; ---------------------------------------------------------------------------
;; Data Maps
;; ---------------------------------------------------------------------------

;; Citizen registry - tracks staked amounts and reputation
(define-map citizens
  { citizen: principal }
  {
    registered-at:     uint,  ;; block height of registration
    stake-amount:      uint,  ;; staked micro-STX
    challenges-filed:  uint,
    petitions-created: uint,
    votes-cast:        uint,
    reputation:        uint   ;; score 0-100, starts at 50
  }
)

;; Properties registered by assessors
(define-map properties
  { property-id: uint }
  {
    owner:            principal,
    assessor:         principal,
    parcel-id:        (string-ascii 64), ;; external parcel reference
    valuation:        uint,              ;; assessed value in micro-STX units
    last-updated:     uint,              ;; block height of last update
    challenge-count:  uint,
    active-challenge: (optional uint)   ;; current open challenge id if any
  }
)

;; Index: parcel-id -> property-id for lookups
(define-map parcel-index
  { parcel-id: (string-ascii 64) }
  { property-id: uint }
)

;; Valuation challenges filed by citizens
(define-map challenges
  { challenge-id: uint }
  {
    property-id:        uint,
    challenger:         principal,
    original-valuation: uint,
    proposed-valuation: uint,
    evidence-hash:      (buff 32),        ;; SHA-256 of off-chain evidence
    rationale:          (string-ascii 256),
    stake-amount:       uint,
    status:             uint,
    created-at:         uint,
    voting-ends-at:     uint,
    votes-for:          uint,
    votes-against:      uint,
    total-vote-weight:  uint,
    finalized-at:       (optional uint)
  }
)

;; Tax policy petitions
(define-map petitions
  { petition-id: uint }
  {
    creator:           principal,
    title:             (string-ascii 128),
    description:       (string-ascii 512),
    policy-hash:       (buff 32),          ;; SHA-256 of full policy document
    target-reduction:  uint,               ;; basis points reduction requested (100 = 1%)
    stake-amount:      uint,
    status:            uint,
    created-at:        uint,
    voting-ends-at:    uint,
    votes-for:         uint,
    votes-against:     uint,
    total-vote-weight: uint,
    signatures:        uint,               ;; simple endorsement count
    finalized-at:      (optional uint)
  }
)

;; Per-voter record for challenge votes
(define-map challenge-votes
  { challenge-id: uint, voter: principal }
  {
    vote-for:    bool,
    vote-weight: uint,
    voted-at:    uint
  }
)

;; Per-voter record for petition votes
(define-map petition-votes
  { petition-id: uint, voter: principal }
  {
    vote-for:    bool,
    vote-weight: uint,
    voted-at:    uint
  }
)

;; Petition endorsement signatures (no stake required)
(define-map petition-signatures
  { petition-id: uint, signer: principal }
  { signed-at: uint }
)

;; Assessor whitelist managed by contract owner
(define-map assessors
  { assessor: principal }
  { active: bool, registered-at: uint }
)

;; ---------------------------------------------------------------------------
;; Private Helpers
;; ---------------------------------------------------------------------------

(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-assessor (addr principal))
  (match (map-get? assessors { assessor: addr })
    entry (get active entry)
    false
  )
)

(define-private (is-registered-citizen (addr principal))
  (is-some (map-get? citizens { citizen: addr }))
)

(define-private (get-citizen-stake (addr principal))
  (match (map-get? citizens { citizen: addr })
    entry (get stake-amount entry)
    u0
  )
)

;; Vote weight: 1 base + 1 per full min-stake increment, capped at 10
(define-private (calc-vote-weight (stake uint))
  (let ((bonus (/ stake (var-get min-stake))))
    (+ u1 (if (> bonus u9) u9 bonus))
  )
)

;; Adjust citizen reputation, clamped to [0, 100]
(define-private (adjust-reputation (addr principal) (delta int))
  (match (map-get? citizens { citizen: addr })
    entry
      (let (
        (current  (to-int (get reputation entry)))
        (new-rep  (+ current delta))
        (clamped  (if (< new-rep 0) 0 (if (> new-rep 100) 100 new-rep)))
      )
        (map-set citizens
          { citizen: addr }
          (merge entry { reputation: (to-uint clamped) })
        )
      )
    false
  )
)

;; ---------------------------------------------------------------------------
;; Governance Administration
;; ---------------------------------------------------------------------------

(define-public (add-assessor (addr principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (map-set assessors { assessor: addr } { active: true, registered-at: stacks-block-height })
    (ok true)
  )
)

(define-public (remove-assessor (addr principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (map-set assessors { assessor: addr } { active: false, registered-at: stacks-block-height })
    (ok true)
  )
)

(define-public (set-voting-period (blocks uint))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (> blocks u0) ERR-INVALID-AMOUNT)
    (var-set voting-period blocks)
    (ok true)
  )
)

(define-public (set-min-stake (amount uint))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (var-set min-stake amount)
    (ok true)
  )
)

(define-public (set-approval-threshold (pct uint))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (and (> pct u0) (<= pct u100)) ERR-INVALID-AMOUNT)
    (var-set approval-threshold pct)
    (ok true)
  )
)

(define-public (set-quorum-threshold (pct uint))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (and (> pct u0) (<= pct u100)) ERR-INVALID-AMOUNT)
    (var-set quorum-threshold pct)
    (ok true)
  )
)

;; ---------------------------------------------------------------------------
;; Citizen Registration and Staking
;; ---------------------------------------------------------------------------

;; Register as a citizen and stake STX to gain voting power
(define-public (register-citizen (stake uint))
  (begin
    (asserts! (not (is-registered-citizen tx-sender)) ERR-CHALLENGE-EXISTS)
    (asserts! (>= stake (var-get min-stake)) ERR-INSUFFICIENT-STAKE)
    (try! (stx-transfer? stake tx-sender (as-contract tx-sender)))
    (map-set citizens
      { citizen: tx-sender }
      {
        registered-at:     stacks-block-height,
        stake-amount:      stake,
        challenges-filed:  u0,
        petitions-created: u0,
        votes-cast:        u0,
        reputation:        u50
      }
    )
    (var-set total-registered-citizens (+ (var-get total-registered-citizens) u1))
    (ok true)
  )
)

;; Increase stake to boost voting weight
(define-public (add-stake (amount uint))
  (let ((entry (unwrap! (map-get? citizens { citizen: tx-sender }) ERR-PROPERTY-NOT-FOUND)))
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (map-set citizens
      { citizen: tx-sender }
      (merge entry { stake-amount: (+ (get stake-amount entry) amount) })
    )
    (ok true)
  )
)

;; Partially withdraw stake (must keep at least min-stake)
(define-public (withdraw-stake (amount uint))
  (let ((entry (unwrap! (map-get? citizens { citizen: tx-sender }) ERR-PROPERTY-NOT-FOUND)))
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (<= amount (get stake-amount entry)) ERR-INSUFFICIENT-STAKE)
    (asserts! (>= (- (get stake-amount entry) amount) (var-get min-stake)) ERR-INSUFFICIENT-STAKE)
    (try! (as-contract (stx-transfer? amount tx-sender tx-sender)))
    (map-set citizens
      { citizen: tx-sender }
      (merge entry { stake-amount: (- (get stake-amount entry) amount) })
    )
    (ok true)
  )
)

;; ---------------------------------------------------------------------------
;; Property Management
;; ---------------------------------------------------------------------------

;; Register a new property with an assessed valuation (assessors only)
(define-public (register-property
    (parcel-id (string-ascii 64))
    (owner      principal)
    (valuation  uint))
  (let ((pid (var-get next-property-id)))
    (asserts! (is-assessor tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (> valuation u0) ERR-ZERO-VALUATION)
    (asserts! (is-none (map-get? parcel-index { parcel-id: parcel-id })) ERR-PROPERTY-EXISTS)
    (map-set properties
      { property-id: pid }
      {
        owner:            owner,
        assessor:         tx-sender,
        parcel-id:        parcel-id,
        valuation:        valuation,
        last-updated:     stacks-block-height,
        challenge-count:  u0,
        active-challenge: none
      }
    )
    (map-set parcel-index { parcel-id: parcel-id } { property-id: pid })
    (var-set next-property-id (+ pid u1))
    (ok pid)
  )
)

;; Update a property's valuation (assessor only, no active challenge allowed)
(define-public (update-valuation (property-id uint) (new-valuation uint))
  (let ((prop (unwrap! (map-get? properties { property-id: property-id }) ERR-PROPERTY-NOT-FOUND)))
    (asserts! (is-assessor tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (> new-valuation u0) ERR-ZERO-VALUATION)
    (asserts! (is-none (get active-challenge prop)) ERR-VOTING-OPEN)
    (map-set properties
      { property-id: property-id }
      (merge prop {
        valuation:    new-valuation,
        last-updated: stacks-block-height,
        assessor:     tx-sender
      })
    )
    (ok true)
  )
)

;; ---------------------------------------------------------------------------
;; Valuation Challenges
;; ---------------------------------------------------------------------------

;; File a formal challenge against a property's current assessed value
(define-public (file-challenge
    (property-id        uint)
    (proposed-valuation uint)
    (evidence-hash      (buff 32))
    (rationale          (string-ascii 256))
    (stake-amount       uint))
  (let (
    (prop  (unwrap! (map-get? properties { property-id: property-id }) ERR-PROPERTY-NOT-FOUND))
    (cid   (var-get next-challenge-id))
    (entry (unwrap! (map-get? citizens { citizen: tx-sender }) ERR-NOT-AUTHORIZED))
  )
    (asserts! (is-registered-citizen tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (not (is-eq tx-sender (get assessor prop))) ERR-SELF-CHALLENGE)
    (asserts! (is-none (get active-challenge prop)) ERR-CHALLENGE-EXISTS)
    (asserts! (> proposed-valuation u0) ERR-ZERO-VALUATION)
    (asserts! (>= stake-amount (var-get min-stake)) ERR-INSUFFICIENT-STAKE)
    (asserts! (>= (get stake-amount entry) stake-amount) ERR-INSUFFICIENT-STAKE)

    (map-set challenges
      { challenge-id: cid }
      {
        property-id:        property-id,
        challenger:         tx-sender,
        original-valuation: (get valuation prop),
        proposed-valuation: proposed-valuation,
        evidence-hash:      evidence-hash,
        rationale:          rationale,
        stake-amount:       stake-amount,
        status:             STATUS-ACTIVE,
        created-at:         stacks-block-height,
        voting-ends-at:     (+ stacks-block-height (var-get voting-period)),
        votes-for:          u0,
        votes-against:      u0,
        total-vote-weight:  u0,
        finalized-at:       none
      }
    )

    ;; Link challenge to property and increment counter
    (map-set properties
      { property-id: property-id }
      (merge prop {
        challenge-count:  (+ (get challenge-count prop) u1),
        active-challenge: (some cid)
      })
    )

    ;; Update challenger stats
    (map-set citizens
      { citizen: tx-sender }
      (merge entry { challenges-filed: (+ (get challenges-filed entry) u1) })
    )

    (var-set next-challenge-id (+ cid u1))
    (ok cid)
  )
)

;; Cast a stake-weighted vote on an active challenge
(define-public (vote-on-challenge (challenge-id uint) (vote-for bool))
  (let (
    (challenge (unwrap! (map-get? challenges { challenge-id: challenge-id }) ERR-CHALLENGE-NOT-FOUND))
    (entry     (unwrap! (map-get? citizens { citizen: tx-sender }) ERR-NOT-AUTHORIZED))
    (weight    (calc-vote-weight (get stake-amount entry)))
  )
    (asserts! (is-registered-citizen tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status challenge) STATUS-ACTIVE) ERR-CHALLENGE-CLOSED)
    (asserts! (<= stacks-block-height (get voting-ends-at challenge)) ERR-VOTING-CLOSED)
    (asserts! (is-none (map-get? challenge-votes { challenge-id: challenge-id, voter: tx-sender })) ERR-ALREADY-VOTED)
    ;; Challenger cannot vote on their own challenge
    (asserts! (not (is-eq tx-sender (get challenger challenge))) ERR-NOT-AUTHORIZED)

    (map-set challenge-votes
      { challenge-id: challenge-id, voter: tx-sender }
      { vote-for: vote-for, vote-weight: weight, voted-at: stacks-block-height }
    )

    (map-set challenges
      { challenge-id: challenge-id }
      (merge challenge {
        votes-for:         (if vote-for (+ (get votes-for challenge) weight) (get votes-for challenge)),
        votes-against:     (if vote-for (get votes-against challenge) (+ (get votes-against challenge) weight)),
        total-vote-weight: (+ (get total-vote-weight challenge) weight)
      })
    )

    (map-set citizens
      { citizen: tx-sender }
      (merge entry { votes-cast: (+ (get votes-cast entry) u1) })
    )

    (ok weight)
  )
)

;; Finalize a challenge after its voting period has ended
(define-public (finalize-challenge (challenge-id uint))
  (let (
    (challenge (unwrap! (map-get? challenges { challenge-id: challenge-id }) ERR-CHALLENGE-NOT-FOUND))
    (prop      (unwrap! (map-get? properties { property-id: (get property-id challenge) }) ERR-PROPERTY-NOT-FOUND))
  )
    (asserts! (is-eq (get status challenge) STATUS-ACTIVE) ERR-ALREADY-FINALIZED)
    (asserts! (> stacks-block-height (get voting-ends-at challenge)) ERR-VOTING-OPEN)

    (let (
      (total-weight (get total-vote-weight challenge))
      (votes-for    (get votes-for challenge))
      (challenger   (get challenger challenge))
      ;; Quorum: enough total vote weight relative to citizen count
      (quorum-met   (>= total-weight
                      (/ (* (var-get total-registered-citizens) (var-get quorum-threshold)) u100)))
      ;; Approval: quorum met AND votes-for >= approval-threshold% of total
      (approved     (and quorum-met
                      (> total-weight u0)
                      (>= (* votes-for u100) (* total-weight (var-get approval-threshold)))))
      (new-status   (if approved STATUS-ACCEPTED STATUS-REJECTED))
    )
      ;; Update challenge record
      (map-set challenges
        { challenge-id: challenge-id }
        (merge challenge {
          status:       new-status,
          finalized-at: (some stacks-block-height)
        })
      )

      ;; Clear active challenge; adopt proposed valuation if accepted
      (map-set properties
        { property-id: (get property-id challenge) }
        (merge prop {
          active-challenge: none,
          valuation:        (if approved (get proposed-valuation challenge) (get valuation prop)),
          last-updated:     (if approved stacks-block-height (get last-updated prop))
        })
      )

      ;; Reputation adjustment for challenger
      (adjust-reputation challenger (if approved 5 (- 0 2)))

      (ok new-status)
    )
  )
)

;; Challenger may withdraw before voting ends (small reputation penalty)
(define-public (withdraw-challenge (challenge-id uint))
  (let (
    (challenge (unwrap! (map-get? challenges { challenge-id: challenge-id }) ERR-CHALLENGE-NOT-FOUND))
    (prop      (unwrap! (map-get? properties { property-id: (get property-id challenge) }) ERR-PROPERTY-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender (get challenger challenge)) ERR-NOT-OWNER)
    (asserts! (is-eq (get status challenge) STATUS-ACTIVE) ERR-ALREADY-FINALIZED)
    (asserts! (<= stacks-block-height (get voting-ends-at challenge)) ERR-VOTING-CLOSED)

    (map-set challenges
      { challenge-id: challenge-id }
      (merge challenge {
        status:       STATUS-WITHDRAWN,
        finalized-at: (some stacks-block-height)
      })
    )
    (map-set properties
      { property-id: (get property-id challenge) }
      (merge prop { active-challenge: none })
    )

    (adjust-reputation tx-sender (- 0 1))
    (ok true)
  )
)

;; ---------------------------------------------------------------------------
;; Tax Policy Petitions
;; ---------------------------------------------------------------------------

;; Create a community petition for a local tax policy change
(define-public (create-petition
    (title            (string-ascii 128))
    (description      (string-ascii 512))
    (policy-hash      (buff 32))
    (target-reduction uint)
    (stake-amount     uint))
  (let (
    (pid   (var-get next-petition-id))
    (entry (unwrap! (map-get? citizens { citizen: tx-sender }) ERR-NOT-AUTHORIZED))
  )
    (asserts! (is-registered-citizen tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (>= stake-amount (var-get min-stake)) ERR-INSUFFICIENT-STAKE)
    (asserts! (>= (get stake-amount entry) stake-amount) ERR-INSUFFICIENT-STAKE)
    ;; target-reduction is in basis points: 1 = 0.01%, 10000 = 100%
    (asserts! (> target-reduction u0) ERR-INVALID-AMOUNT)
    (asserts! (<= target-reduction u10000) ERR-INVALID-AMOUNT)

    (map-set petitions
      { petition-id: pid }
      {
        creator:           tx-sender,
        title:             title,
        description:       description,
        policy-hash:       policy-hash,
        target-reduction:  target-reduction,
        stake-amount:      stake-amount,
        status:            PETITION-ACTIVE,
        created-at:        stacks-block-height,
        voting-ends-at:    (+ stacks-block-height (var-get voting-period)),
        votes-for:         u0,
        votes-against:     u0,
        total-vote-weight: u0,
        signatures:        u1, ;; creator counts as first endorser
        finalized-at:      none
      }
    )

    ;; Auto-sign for the creator
    (map-set petition-signatures
      { petition-id: pid, signer: tx-sender }
      { signed-at: stacks-block-height }
    )

    (map-set citizens
      { citizen: tx-sender }
      (merge entry { petitions-created: (+ (get petitions-created entry) u1) })
    )

    (var-set next-petition-id (+ pid u1))
    (ok pid)
  )
)

;; Endorse a petition without casting a weighted vote
(define-public (sign-petition (petition-id uint))
  (let (
    (petition (unwrap! (map-get? petitions { petition-id: petition-id }) ERR-PETITION-NOT-FOUND))
  )
    (asserts! (is-eq (get status petition) PETITION-ACTIVE) ERR-PETITION-CLOSED)
    (asserts! (<= stacks-block-height (get voting-ends-at petition)) ERR-VOTING-CLOSED)
    (asserts! (is-none (map-get? petition-signatures { petition-id: petition-id, signer: tx-sender })) ERR-ALREADY-VOTED)

    (map-set petition-signatures
      { petition-id: petition-id, signer: tx-sender }
      { signed-at: stacks-block-height }
    )
    (map-set petitions
      { petition-id: petition-id }
      (merge petition { signatures: (+ (get signatures petition) u1) })
    )

    (ok (+ (get signatures petition) u1))
  )
)

;; Cast a stake-weighted vote on a petition
(define-public (vote-on-petition (petition-id uint) (vote-for bool))
  (let (
    (petition (unwrap! (map-get? petitions { petition-id: petition-id }) ERR-PETITION-NOT-FOUND))
    (entry    (unwrap! (map-get? citizens { citizen: tx-sender }) ERR-NOT-AUTHORIZED))
    (weight   (calc-vote-weight (get stake-amount entry)))
  )
    (asserts! (is-registered-citizen tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status petition) PETITION-ACTIVE) ERR-PETITION-CLOSED)
    (asserts! (<= stacks-block-height (get voting-ends-at petition)) ERR-VOTING-CLOSED)
    (asserts! (is-none (map-get? petition-votes { petition-id: petition-id, voter: tx-sender })) ERR-ALREADY-VOTED)
    ;; Petition creator cannot vote on their own petition
    (asserts! (not (is-eq tx-sender (get creator petition))) ERR-NOT-AUTHORIZED)

    (map-set petition-votes
      { petition-id: petition-id, voter: tx-sender }
      { vote-for: vote-for, vote-weight: weight, voted-at: stacks-block-height }
    )

    (map-set petitions
      { petition-id: petition-id }
      (merge petition {
        votes-for:         (if vote-for (+ (get votes-for petition) weight) (get votes-for petition)),
        votes-against:     (if vote-for (get votes-against petition) (+ (get votes-against petition) weight)),
        total-vote-weight: (+ (get total-vote-weight petition) weight)
      })
    )

    (map-set citizens
      { citizen: tx-sender }
      (merge entry { votes-cast: (+ (get votes-cast entry) u1) })
    )

    (ok weight)
  )
)

;; Finalize a petition after voting has ended
(define-public (finalize-petition (petition-id uint))
  (let (
    (petition (unwrap! (map-get? petitions { petition-id: petition-id }) ERR-PETITION-NOT-FOUND))
  )
    (asserts! (is-eq (get status petition) PETITION-ACTIVE) ERR-ALREADY-FINALIZED)
    (asserts! (> stacks-block-height (get voting-ends-at petition)) ERR-VOTING-OPEN)

    (let (
      (total-weight (get total-vote-weight petition))
      (votes-for    (get votes-for petition))
      (quorum-met   (>= total-weight
                      (/ (* (var-get total-registered-citizens) (var-get quorum-threshold)) u100)))
      (approved     (and quorum-met
                      (> total-weight u0)
                      (>= (* votes-for u100) (* total-weight (var-get approval-threshold)))))
      (new-status   (if approved PETITION-PASSED PETITION-FAILED))
    )
      (map-set petitions
        { petition-id: petition-id }
        (merge petition {
          status:       new-status,
          finalized-at: (some stacks-block-height)
        })
      )

      ;; Reputation reward/penalty for creator
      (adjust-reputation (get creator petition) (if approved 10 (- 0 1)))

      (ok new-status)
    )
  )
)

;; Cancel a petition (creator only, before voting ends)
(define-public (cancel-petition (petition-id uint))
  (let (
    (petition (unwrap! (map-get? petitions { petition-id: petition-id }) ERR-PETITION-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender (get creator petition)) ERR-NOT-OWNER)
    (asserts! (is-eq (get status petition) PETITION-ACTIVE) ERR-ALREADY-FINALIZED)
    (asserts! (<= stacks-block-height (get voting-ends-at petition)) ERR-VOTING-CLOSED)

    (map-set petitions
      { petition-id: petition-id }
      (merge petition {
        status:       PETITION-CANCELED,
        finalized-at: (some stacks-block-height)
      })
    )

    (adjust-reputation tx-sender (- 0 2))
    (ok true)
  )
)

;; ---------------------------------------------------------------------------
;; Read-Only Functions
;; ---------------------------------------------------------------------------

(define-read-only (get-property (property-id uint))
  (map-get? properties { property-id: property-id })
)

(define-read-only (get-property-by-parcel (parcel-id (string-ascii 64)))
  (match (map-get? parcel-index { parcel-id: parcel-id })
    idx (map-get? properties { property-id: (get property-id idx) })
    none
  )
)

(define-read-only (get-challenge (challenge-id uint))
  (map-get? challenges { challenge-id: challenge-id })
)

(define-read-only (get-petition (petition-id uint))
  (map-get? petitions { petition-id: petition-id })
)

(define-read-only (get-citizen (addr principal))
  (map-get? citizens { citizen: addr })
)

(define-read-only (get-challenge-vote (challenge-id uint) (voter principal))
  (map-get? challenge-votes { challenge-id: challenge-id, voter: voter })
)

(define-read-only (get-petition-vote (petition-id uint) (voter principal))
  (map-get? petition-votes { petition-id: petition-id, voter: voter })
)

(define-read-only (get-petition-signature (petition-id uint) (signer principal))
  (map-get? petition-signatures { petition-id: petition-id, signer: signer })
)

(define-read-only (is-assessor-active (addr principal))
  (is-assessor addr)
)

(define-read-only (get-citizen-vote-weight (addr principal))
  (calc-vote-weight (get-citizen-stake addr))
)

(define-read-only (is-challenge-voting-open (challenge-id uint))
  (match (map-get? challenges { challenge-id: challenge-id })
    challenge (and
      (is-eq (get status challenge) STATUS-ACTIVE)
      (<= stacks-block-height (get voting-ends-at challenge)))
    false
  )
)

(define-read-only (is-petition-voting-open (petition-id uint))
  (match (map-get? petitions { petition-id: petition-id })
    petition (and
      (is-eq (get status petition) PETITION-ACTIVE)
      (<= stacks-block-height (get voting-ends-at petition)))
    false
  )
)

(define-read-only (get-challenge-summary (challenge-id uint))
  (match (map-get? challenges { challenge-id: challenge-id })
    challenge
      (some {
        challenge-id:       challenge-id,
        status:             (get status challenge),
        original-valuation: (get original-valuation challenge),
        proposed-valuation: (get proposed-valuation challenge),
        votes-for:          (get votes-for challenge),
        votes-against:      (get votes-against challenge),
        total-vote-weight:  (get total-vote-weight challenge),
        voting-ends-at:     (get voting-ends-at challenge),
        finalized-at:       (get finalized-at challenge)
      })
    none
  )
)

(define-read-only (get-petition-summary (petition-id uint))
  (match (map-get? petitions { petition-id: petition-id })
    petition
      (some {
        petition-id:       petition-id,
        title:             (get title petition),
        status:            (get status petition),
        target-reduction:  (get target-reduction petition),
        signatures:        (get signatures petition),
        votes-for:         (get votes-for petition),
        votes-against:     (get votes-against petition),
        total-vote-weight: (get total-vote-weight petition),
        voting-ends-at:    (get voting-ends-at petition),
        finalized-at:      (get finalized-at petition)
      })
    none
  )
)

(define-read-only (get-governance-params)
  {
    voting-period:      (var-get voting-period),
    min-stake:          (var-get min-stake),
    quorum-threshold:   (var-get quorum-threshold),
    approval-threshold: (var-get approval-threshold),
    total-citizens:     (var-get total-registered-citizens)
  }
)

(define-read-only (get-contract-stats)
  {
    next-property-id:  (var-get next-property-id),
    next-challenge-id: (var-get next-challenge-id),
    next-petition-id:  (var-get next-petition-id),
    total-citizens:    (var-get total-registered-citizens)
  }
)
