;; IDDAO - Blockchain Digital Identity DAO for Refugees
;; A decentralized identity verification and governance system for displaced persons

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-params (err u104))
(define-constant err-already-verified (err u105))
(define-constant err-not-verified (err u106))
(define-constant err-insufficient-verifications (err u107))
(define-constant err-proposal-expired (err u108))
(define-constant err-already-voted (err u109))
(define-constant err-proposal-not-found (err u110))
(define-constant err-credential-revoked (err u111))
(define-constant err-self-verification (err u112))

;; Minimum verifications required for identity approval
(define-constant min-verifications u3)

;; Proposal voting period in blocks
(define-constant proposal-duration u144) ;; ~24 hours at 10 min blocks

;; Data Variables
(define-data-var identity-counter uint u0)
(define-data-var credential-counter uint u0)
(define-data-var proposal-counter uint u0)
(define-data-var verification-threshold uint u3)
(define-data-var total-members uint u0)

;; Identity structure
(define-map identities
  { user: principal }
  {
    identity-id: uint,
    data-hash: (buff 32),
    registered-at: uint,
    verification-count: uint,
    is-verified: bool,
    reputation-score: uint,
    status: (string-ascii 20)
  }
)

;; Verification records - tracks who verified whom
(define-map verifications
  { verifier: principal, subject: principal }
  {
    verified-at: uint,
    verification-type: (string-ascii 50),
    is-active: bool
  }
)

;; Credentials issued to identities
(define-map credentials
  { credential-id: uint }
  {
    holder: principal,
    issuer: principal,
    credential-type: (string-ascii 50),
    data-hash: (buff 32),
    issued-at: uint,
    expires-at: uint,
    is-revoked: bool,
    revoked-at: uint
  }
)

;; Credential ownership mapping
(define-map user-credentials
  { user: principal, credential-id: uint }
  { owned: bool }
)

;; Governance proposals
(define-map proposals
  { proposal-id: uint }
  {
    proposer: principal,
    title: (string-ascii 100),
    description: (string-utf8 500),
    created-at: uint,
    ends-at: uint,
    votes-for: uint,
    votes-against: uint,
    is-executed: bool,
    proposal-type: (string-ascii 30)
  }
)

;; Vote tracking
(define-map votes
  { voter: principal, proposal-id: uint }
  { vote: bool, voted-at: uint }
)

;; Reputation tracking
(define-map reputation-history
  { user: principal, action: (string-ascii 50), timestamp: uint }
  { points: uint, reason: (string-utf8 200) }
)

;; Activity tracking
(define-map user-activity
  { user: principal }
  {
    verifications-given: uint,
    verifications-received: uint,
    credentials-issued: uint,
    credentials-held: uint,
    proposals-created: uint,
    votes-cast: uint,
    last-active: uint
  }
)

;; Private Functions

;; Calculate reputation score based on activity
(define-private (calculate-reputation (user principal))
  (let
    (
      (activity (default-to
        { verifications-given: u0, verifications-received: u0, credentials-issued: u0,
          credentials-held: u0, proposals-created: u0, votes-cast: u0, last-active: u0 }
        (map-get? user-activity { user: user })))
    )
    (+
      (* (get verifications-given activity) u10)
      (* (get verifications-received activity) u5)
      (* (get credentials-issued activity) u3)
      (* (get credentials-held activity) u2)
      (* (get proposals-created activity) u15)
      (* (get votes-cast activity) u1)
    )
  )
)

;; Update user activity stats
(define-private (update-activity-internal
  (user principal)
  (verifications-given uint)
  (verifications-received uint)
  (credentials-issued uint)
  (credentials-held uint)
  (proposals-created uint)
  (votes-cast uint)
  (current-height uint))
  (let
    (
      (current-activity (default-to
        { verifications-given: u0, verifications-received: u0, credentials-issued: u0,
          credentials-held: u0, proposals-created: u0, votes-cast: u0, last-active: u0 }
        (map-get? user-activity { user: user })))
    )
    (map-set user-activity
      { user: user }
      {
        verifications-given: (+ (get verifications-given current-activity) verifications-given),
        verifications-received: (+ (get verifications-received current-activity) verifications-received),
        credentials-issued: (+ (get credentials-issued current-activity) credentials-issued),
        credentials-held: (+ (get credentials-held current-activity) credentials-held),
        proposals-created: (+ (get proposals-created current-activity) proposals-created),
        votes-cast: (+ (get votes-cast current-activity) votes-cast),
        last-active: current-height
      }
    )
  )
)

;; Public Functions

;; Register a new identity
(define-public (register-identity (data-hash (buff 32)))
  (let
    (
      (caller tx-sender)
      (new-id (+ (var-get identity-counter) u1))
      (current-height stacks-block-height)
    )
    (asserts! (is-none (map-get? identities { user: caller })) err-already-exists)
    (map-set identities
      { user: caller }
      {
        identity-id: new-id,
        data-hash: data-hash,
        registered-at: current-height,
        verification-count: u0,
        is-verified: false,
        reputation-score: u0,
        status: "pending"
      }
    )
    (var-set identity-counter new-id)
    (var-set total-members (+ (var-get total-members) u1))
    (update-activity-internal caller u0 u0 u0 u0 u0 u0 current-height)
    (ok new-id)
  )
)

;; Verify another user's identity
(define-public (verify-identity (subject principal) (verification-type (string-ascii 50)))
  (let
    (
      (caller tx-sender)
      (subject-identity (unwrap! (map-get? identities { user: subject }) err-not-found))
      (caller-identity (unwrap! (map-get? identities { user: caller }) err-not-found))
      (current-height stacks-block-height)
    )
    (asserts! (not (is-eq caller subject)) err-self-verification)
    (asserts! (get is-verified caller-identity) err-not-verified)
    (asserts! (is-none (map-get? verifications { verifier: caller, subject: subject })) err-already-verified)
    
    ;; Record verification
    (map-set verifications
      { verifier: caller, subject: subject }
      {
        verified-at: current-height,
        verification-type: verification-type,
        is-active: true
      }
    )
    
    ;; Update subject's verification count
    (let
      (
        (new-count (+ (get verification-count subject-identity) u1))
        (is-now-verified (>= new-count (var-get verification-threshold)))
      )
      (map-set identities
        { user: subject }
        (merge subject-identity
          {
            verification-count: new-count,
            is-verified: is-now-verified,
            status: (if is-now-verified "verified" "pending")
          }
        )
      )
      
      ;; Update activity
      (update-activity-internal caller u1 u0 u0 u0 u0 u0 current-height)
      (update-activity-internal subject u0 u1 u0 u0 u0 u0 current-height)
      
      ;; Update reputation scores
      (map-set identities
        { user: caller }
        (merge caller-identity { reputation-score: (calculate-reputation caller) })
      )
      (map-set identities
        { user: subject }
        (merge subject-identity { reputation-score: (calculate-reputation subject) })
      )
      
      (ok new-count)
    )
  )
)

;; Revoke a verification
(define-public (revoke-verification (subject principal))
  (let
    (
      (caller tx-sender)
      (verification (unwrap! (map-get? verifications { verifier: caller, subject: subject }) err-not-found))
      (subject-identity (unwrap! (map-get? identities { user: subject }) err-not-found))
    )
    (asserts! (get is-active verification) err-not-found)
    
    ;; Deactivate verification
    (map-set verifications
      { verifier: caller, subject: subject }
      (merge verification { is-active: false })
    )
    
    ;; Update subject's verification count
    (let
      (
        (new-count (- (get verification-count subject-identity) u1))
        (is-still-verified (>= new-count (var-get verification-threshold)))
      )
      (map-set identities
        { user: subject }
        (merge subject-identity
          {
            verification-count: new-count,
            is-verified: is-still-verified,
            status: (if is-still-verified "verified" "pending")
          }
        )
      )
      (ok new-count)
    )
  )
)

;; Issue a credential to a verified identity
(define-public (issue-credential
  (holder principal)
  (credential-type (string-ascii 50))
  (data-hash (buff 32))
  (expires-at uint))
  (let
    (
      (caller tx-sender)
      (issuer-identity (unwrap! (map-get? identities { user: caller }) err-not-found))
      (holder-identity (unwrap! (map-get? identities { user: holder }) err-not-found))
      (new-credential-id (+ (var-get credential-counter) u1))
      (current-height stacks-block-height)
    )
    (asserts! (get is-verified issuer-identity) err-not-verified)
    (asserts! (get is-verified holder-identity) err-not-verified)
    (asserts! (> expires-at current-height) err-invalid-params)
    
    ;; Create credential
    (map-set credentials
      { credential-id: new-credential-id }
      {
        holder: holder,
        issuer: caller,
        credential-type: credential-type,
        data-hash: data-hash,
        issued-at: current-height,
        expires-at: expires-at,
        is-revoked: false,
        revoked-at: u0
      }
    )
    
    ;; Map credential to holder
    (map-set user-credentials
      { user: holder, credential-id: new-credential-id }
      { owned: true }
    )
    
    (var-set credential-counter new-credential-id)
    
    ;; Update activity
    (update-activity-internal caller u0 u0 u1 u0 u0 u0 current-height)
    (update-activity-internal holder u0 u0 u0 u1 u0 u0 current-height)
    
    (ok new-credential-id)
  )
)

;; Revoke a credential
(define-public (revoke-credential (credential-id uint))
  (let
    (
      (caller tx-sender)
      (credential (unwrap! (map-get? credentials { credential-id: credential-id }) err-not-found))
      (current-height stacks-block-height)
    )
    (asserts! (is-eq caller (get issuer credential)) err-unauthorized)
    (asserts! (not (get is-revoked credential)) err-credential-revoked)
    
    (map-set credentials
      { credential-id: credential-id }
      (merge credential
        {
          is-revoked: true,
          revoked-at: current-height
        }
      )
    )
    (ok true)
  )
)

;; Submit a governance proposal
(define-public (submit-proposal
  (title (string-ascii 100))
  (description (string-utf8 500))
  (proposal-type (string-ascii 30)))
  (let
    (
      (caller tx-sender)
      (caller-identity (unwrap! (map-get? identities { user: caller }) err-not-found))
      (new-proposal-id (+ (var-get proposal-counter) u1))
      (current-height stacks-block-height)
    )
    (asserts! (get is-verified caller-identity) err-not-verified)
    
    (map-set proposals
      { proposal-id: new-proposal-id }
      {
        proposer: caller,
        title: title,
        description: description,
        created-at: current-height,
        ends-at: (+ current-height proposal-duration),
        votes-for: u0,
        votes-against: u0,
        is-executed: false,
        proposal-type: proposal-type
      }
    )
    
    (var-set proposal-counter new-proposal-id)
    (update-activity-internal caller u0 u0 u0 u0 u1 u0 current-height)
    (ok new-proposal-id)
  )
)

;; Vote on a proposal
(define-public (vote-on-proposal (proposal-id uint) (vote-for bool))
  (let
    (
      (caller tx-sender)
      (caller-identity (unwrap! (map-get? identities { user: caller }) err-not-found))
      (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id }) err-proposal-not-found))
      (current-height stacks-block-height)
    )
    (asserts! (get is-verified caller-identity) err-not-verified)
    (asserts! (<= current-height (get ends-at proposal)) err-proposal-expired)
    (asserts! (is-none (map-get? votes { voter: caller, proposal-id: proposal-id })) err-already-voted)
    
    ;; Record vote
    (map-set votes
      { voter: caller, proposal-id: proposal-id }
      { vote: vote-for, voted-at: current-height }
    )
    
    ;; Update proposal vote count
    (map-set proposals
      { proposal-id: proposal-id }
      (merge proposal
        {
          votes-for: (if vote-for (+ (get votes-for proposal) u1) (get votes-for proposal)),
          votes-against: (if vote-for (get votes-against proposal) (+ (get votes-against proposal) u1))
        }
      )
    )
    
    (update-activity-internal caller u0 u0 u0 u0 u0 u1 current-height)
    (ok true)
  )
)

;; Update verification threshold (owner only)
(define-public (set-verification-threshold (new-threshold uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> new-threshold u0) err-invalid-params)
    (var-set verification-threshold new-threshold)
    (ok true)
  )
)

;; Read-Only Functions

;; Get identity information
(define-read-only (get-identity (user principal))
  (map-get? identities { user: user })
)

;; Get verification status between two users
(define-read-only (get-verification (verifier principal) (subject principal))
  (map-get? verifications { verifier: verifier, subject: subject })
)

;; Get credential details
(define-read-only (get-credential (credential-id uint))
  (map-get? credentials { credential-id: credential-id })
)

;; Check if user owns a credential
(define-read-only (owns-credential (user principal) (credential-id uint))
  (default-to false
    (get owned (map-get? user-credentials { user: user, credential-id: credential-id }))
  )
)

;; Get proposal details
(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals { proposal-id: proposal-id })
)

;; Get vote details
(define-read-only (get-vote (voter principal) (proposal-id uint))
  (map-get? votes { voter: voter, proposal-id: proposal-id })
)

;; Get user activity
(define-read-only (get-user-activity (user principal))
  (map-get? user-activity { user: user })
)

;; Calculate current reputation score
(define-read-only (get-reputation-score (user principal))
  (ok (calculate-reputation user))
)

;; Check if user is verified
(define-read-only (is-verified (user principal))
  (default-to false
    (get is-verified (map-get? identities { user: user }))
  )
)

;; Get verification count for user
(define-read-only (get-verification-count (user principal))
  (default-to u0
    (get verification-count (map-get? identities { user: user }))
  )
)

;; Get current verification threshold
(define-read-only (get-verification-threshold)
  (ok (var-get verification-threshold))
)

;; Get total number of registered members
(define-read-only (get-total-members)
  (ok (var-get total-members))
)

;; Get total credentials issued
(define-read-only (get-total-credentials)
  (ok (var-get credential-counter))
)

;; Get total proposals
(define-read-only (get-total-proposals)
  (ok (var-get proposal-counter))
)

;; Check if proposal is active
(define-read-only (is-proposal-active (proposal-id uint))
  (match (map-get? proposals { proposal-id: proposal-id })
    proposal (ok (and
      (<= stacks-block-height (get ends-at proposal))
      (not (get is-executed proposal))
    ))
    err-proposal-not-found
  )
)

;; Get proposal results
(define-read-only (get-proposal-results (proposal-id uint))
  (match (map-get? proposals { proposal-id: proposal-id })
    proposal (ok {
      votes-for: (get votes-for proposal),
      votes-against: (get votes-against proposal),
      passed: (> (get votes-for proposal) (get votes-against proposal))
    })
    err-proposal-not-found
  )
)

;; Check if credential is valid (not revoked and not expired)
(define-read-only (is-credential-valid (credential-id uint))
  (match (map-get? credentials { credential-id: credential-id })
    credential (ok (and
      (not (get is-revoked credential))
      (> (get expires-at credential) stacks-block-height)
    ))
    err-not-found
  )
)

