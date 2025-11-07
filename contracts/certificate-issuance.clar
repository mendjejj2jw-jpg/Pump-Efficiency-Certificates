;; title: certificate-issuance
;; version: 1.0.0
;; summary: Mint certificates from verified post-upgrade savings
;; description: Issues tradable certificates representing verified energy efficiency improvements

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-unauthorized (err u201))
(define-constant err-not-found (err u202))
(define-constant err-insufficient-balance (err u203))
(define-constant err-invalid-amount (err u204))
(define-constant err-already-minted (err u205))
(define-constant err-no-savings (err u206))
(define-constant err-invalid-recipient (err u207))
(define-constant err-self-transfer (err u208))
(define-constant err-certificate-revoked (err u209))

;; Certificate represents 1 kWh saved annually
(define-constant certificate-precision u1000000)

;; Data Variables
(define-data-var certificate-counter uint u0)
(define-data-var total-certificates-minted uint u0)
(define-data-var total-kwh-saved uint u0)

;; Data Maps

;; Certificate details
(define-map certificates
  { certificate-id: uint }
  {
    pump-id: (string-ascii 64),
    owner: principal,
    kwh-savings-annual: uint,
    baseline-kwh: uint,
    post-upgrade-kwh: uint,
    flow-rate: uint,
    mint-timestamp: uint,
    mint-block: uint,
    is-revoked: bool,
    revocation-reason: (optional (string-ascii 256))
  }
)

;; Owner balances (total certificates owned)
(define-map certificate-balances
  { owner: principal }
  { balance: uint }
)

;; Pump ID to certificate mapping (prevents double-minting)
(define-map pump-certificates
  { pump-id: (string-ascii 64) }
  { certificate-id: uint, is-minted: bool }
)

;; Certificate ownership history
(define-map certificate-transfers
  { certificate-id: uint, transfer-index: uint }
  {
    from: principal,
    to: principal,
    timestamp: uint
  }
)

;; Transfer counter per certificate
(define-map certificate-transfer-count
  { certificate-id: uint }
  { count: uint }
)

;; Authorized minters (can mint certificates after verification)
(define-map authorized-minters
  { minter: principal }
  { is-authorized: bool }
)

;; Read-only functions

(define-read-only (get-certificate (certificate-id uint))
  (ok (map-get? certificates { certificate-id: certificate-id }))
)

(define-read-only (get-certificate-by-pump (pump-id (string-ascii 64)))
  (match (map-get? pump-certificates { pump-id: pump-id })
    cert-data (get-certificate (get certificate-id cert-data))
    (ok none)
  )
)

(define-read-only (get-balance (owner principal))
  (ok (default-to u0 (get balance (map-get? certificate-balances { owner: owner }))))
)

(define-read-only (get-certificate-counter)
  (ok (var-get certificate-counter))
)

(define-read-only (get-total-certificates-minted)
  (ok (var-get total-certificates-minted))
)

(define-read-only (get-total-kwh-saved)
  (ok (var-get total-kwh-saved))
)

(define-read-only (is-minter-authorized (minter principal))
  (default-to false (get is-authorized (map-get? authorized-minters { minter: minter })))
)

(define-read-only (calculate-savings-percentage
  (baseline-kwh uint)
  (post-upgrade-kwh uint))
  (if (is-eq baseline-kwh u0)
    (ok u0)
    (ok (/ (* (- baseline-kwh post-upgrade-kwh) u100) baseline-kwh))
  )
)

(define-read-only (get-transfer-history
  (certificate-id uint)
  (transfer-index uint))
  (ok (map-get? certificate-transfers { certificate-id: certificate-id, transfer-index: transfer-index }))
)

(define-read-only (get-transfer-count (certificate-id uint))
  (ok (default-to u0 (get count (map-get? certificate-transfer-count { certificate-id: certificate-id }))))
)

;; Private functions

(define-private (is-valid-amount (amount uint))
  (> amount u0)
)

(define-private (calculate-annual-savings
  (baseline-kwh-per-m3 uint)
  (post-kwh-per-m3 uint)
  (flow-rate uint)
  (annual-hours uint))
  (let
    (
      (baseline-annual (* (* baseline-kwh-per-m3 flow-rate) annual-hours))
      (post-annual (* (* post-kwh-per-m3 flow-rate) annual-hours))
    )
    (if (> baseline-annual post-annual)
      (- baseline-annual post-annual)
      u0
    )
  )
)

(define-private (record-transfer
  (certificate-id uint)
  (from principal)
  (to principal))
  (let
    (
      (current-count (default-to u0 (get count (map-get? certificate-transfer-count { certificate-id: certificate-id }))))
      (new-count (+ current-count u1))
    )
    (map-set certificate-transfers
      { certificate-id: certificate-id, transfer-index: new-count }
      { from: from, to: to, timestamp: stacks-block-height }
    )
    (map-set certificate-transfer-count
      { certificate-id: certificate-id }
      { count: new-count }
    )
    true
  )
)

;; Public functions

(define-public (mint-certificate
  (pump-id (string-ascii 64))
  (recipient principal)
  (baseline-kwh-per-m3 uint)
  (post-upgrade-kwh-per-m3 uint)
  (flow-rate uint)
  (annual-operating-hours uint))
  (let
    (
      (caller tx-sender)
      (annual-savings (calculate-annual-savings baseline-kwh-per-m3 post-upgrade-kwh-per-m3 flow-rate annual-operating-hours))
      (new-cert-id (+ (var-get certificate-counter) u1))
      (recipient-balance (default-to u0 (get balance (map-get? certificate-balances { owner: recipient }))))
    )
    ;; Validations
    (asserts! (is-minter-authorized caller) err-unauthorized)
    (asserts! (> annual-savings u0) err-no-savings)
    (asserts! (not (is-eq recipient contract-owner)) err-invalid-recipient)
    (asserts! (is-none (map-get? pump-certificates { pump-id: pump-id })) err-already-minted)
    
    ;; Create certificate
    (map-set certificates
      { certificate-id: new-cert-id }
      {
        pump-id: pump-id,
        owner: recipient,
        kwh-savings-annual: annual-savings,
        baseline-kwh: (* (* baseline-kwh-per-m3 flow-rate) annual-operating-hours),
        post-upgrade-kwh: (* (* post-upgrade-kwh-per-m3 flow-rate) annual-operating-hours),
        flow-rate: flow-rate,
        mint-timestamp: stacks-block-height,
        mint-block: stacks-block-height,
        is-revoked: false,
        revocation-reason: none
      }
    )
    
    ;; Mark pump as having certificate
    (map-set pump-certificates
      { pump-id: pump-id }
      { certificate-id: new-cert-id, is-minted: true }
    )
    
    ;; Update recipient balance
    (map-set certificate-balances
      { owner: recipient }
      { balance: (+ recipient-balance u1) }
    )
    
    ;; Record initial transfer (mint)
    (record-transfer new-cert-id contract-owner recipient)
    
    ;; Update global counters
    (var-set certificate-counter new-cert-id)
    (var-set total-certificates-minted (+ (var-get total-certificates-minted) u1))
    (var-set total-kwh-saved (+ (var-get total-kwh-saved) annual-savings))
    
    (ok new-cert-id)
  )
)

(define-public (transfer-certificate
  (certificate-id uint)
  (recipient principal))
  (let
    (
      (caller tx-sender)
      (certificate (unwrap! (map-get? certificates { certificate-id: certificate-id }) err-not-found))
      (current-owner (get owner certificate))
      (sender-balance (default-to u0 (get balance (map-get? certificate-balances { owner: caller }))))
      (recipient-balance (default-to u0 (get balance (map-get? certificate-balances { owner: recipient }))))
    )
    ;; Validations
    (asserts! (is-eq caller current-owner) err-unauthorized)
    (asserts! (not (is-eq caller recipient)) err-self-transfer)
    (asserts! (not (get is-revoked certificate)) err-certificate-revoked)
    (asserts! (>= sender-balance u1) err-insufficient-balance)
    
    ;; Update certificate owner
    (map-set certificates
      { certificate-id: certificate-id }
      (merge certificate { owner: recipient })
    )
    
    ;; Update balances
    (map-set certificate-balances
      { owner: caller }
      { balance: (- sender-balance u1) }
    )
    (map-set certificate-balances
      { owner: recipient }
      { balance: (+ recipient-balance u1) }
    )
    
    ;; Record transfer
    (record-transfer certificate-id caller recipient)
    
    (ok true)
  )
)

(define-public (revoke-certificate
  (certificate-id uint)
  (reason (string-ascii 256)))
  (let
    (
      (certificate (unwrap! (map-get? certificates { certificate-id: certificate-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (not (get is-revoked certificate)) err-certificate-revoked)
    
    (map-set certificates
      { certificate-id: certificate-id }
      (merge certificate { is-revoked: true, revocation-reason: (some reason) })
    )
    
    (ok true)
  )
)

(define-public (add-minter (minter principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set authorized-minters { minter: minter } { is-authorized: true }))
  )
)

(define-public (remove-minter (minter principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set authorized-minters { minter: minter } { is-authorized: false }))
  )
)

