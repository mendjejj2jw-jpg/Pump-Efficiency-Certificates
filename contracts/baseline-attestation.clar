;; title: baseline-attestation
;; version: 1.0.0
;; summary: Records baseline pump performance measurements before efficiency upgrades
;; description: Provides immutable attestation of pre-upgrade energy consumption metrics

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-unauthorized (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-not-found (err u103))
(define-constant err-invalid-metric (err u104))
(define-constant err-invalid-pump-id (err u105))
(define-constant err-attestation-locked (err u106))

;; Data Variables
(define-data-var attestation-counter uint u0)
(define-data-var total-pumps-registered uint u0)

;; Data Maps
;; Main attestation storage: pump-id -> attestation details
(define-map pump-attestations
  { pump-id: (string-ascii 64) }
  {
    operator: principal,
    baseline-kwh-per-cubic-meter: uint,
    flow-rate-cubic-meters-per-hour: uint,
    timestamp: uint,
    location: (string-ascii 128),
    pump-model: (string-ascii 64),
    attestation-id: uint,
    is-locked: bool,
    verifier: (optional principal)
  }
)

;; Operator to pump IDs mapping
(define-map operator-pumps
  { operator: principal }
  { pump-ids: (list 100 (string-ascii 64)) }
)

;; Attestation ID to pump ID reverse lookup
(define-map attestation-lookup
  { attestation-id: uint }
  { pump-id: (string-ascii 64) }
)

;; Authorized verifiers
(define-map authorized-verifiers
  { verifier: principal }
  { is-authorized: bool }
)

;; Read-only functions

(define-read-only (get-attestation (pump-id (string-ascii 64)))
  (ok (map-get? pump-attestations { pump-id: pump-id }))
)

(define-read-only (get-attestation-by-id (attestation-id uint))
  (match (map-get? attestation-lookup { attestation-id: attestation-id })
    lookup-data (get-attestation (get pump-id lookup-data))
    (ok none)
  )
)

(define-read-only (get-operator-pumps (operator principal))
  (ok (map-get? operator-pumps { operator: operator }))
)

(define-read-only (get-attestation-counter)
  (ok (var-get attestation-counter))
)

(define-read-only (get-total-pumps-registered)
  (ok (var-get total-pumps-registered))
)

(define-read-only (is-verifier-authorized (verifier principal))
  (default-to false (get is-authorized (map-get? authorized-verifiers { verifier: verifier })))
)

(define-read-only (calculate-annual-baseline-consumption 
  (baseline-kwh-per-cubic-meter uint)
  (flow-rate uint)
  (annual-hours uint))
  (ok (* (* baseline-kwh-per-cubic-meter flow-rate) annual-hours))
)

;; Private functions

(define-private (is-valid-metric (value uint))
  (and (> value u0) (<= value u1000000))
)

(define-private (is-valid-pump-id (pump-id (string-ascii 64)))
  (> (len pump-id) u0)
)

;; Public functions

(define-public (create-attestation
  (pump-id (string-ascii 64))
  (baseline-kwh-per-cubic-meter uint)
  (flow-rate-cubic-meters-per-hour uint)
  (location (string-ascii 128))
  (pump-model (string-ascii 64)))
  (let
    (
      (caller tx-sender)
      (new-attestation-id (+ (var-get attestation-counter) u1))
      (block-height-now stacks-block-height)
    )
    ;; Validations
    (asserts! (is-valid-pump-id pump-id) err-invalid-pump-id)
    (asserts! (is-none (map-get? pump-attestations { pump-id: pump-id })) err-already-exists)
    (asserts! (is-valid-metric baseline-kwh-per-cubic-meter) err-invalid-metric)
    (asserts! (is-valid-metric flow-rate-cubic-meters-per-hour) err-invalid-metric)
    
    ;; Store attestation
    (map-set pump-attestations
      { pump-id: pump-id }
      {
        operator: caller,
        baseline-kwh-per-cubic-meter: baseline-kwh-per-cubic-meter,
        flow-rate-cubic-meters-per-hour: flow-rate-cubic-meters-per-hour,
        timestamp: block-height-now,
        location: location,
        pump-model: pump-model,
        attestation-id: new-attestation-id,
        is-locked: false,
        verifier: none
      }
    )
    
    ;; Store reverse lookup
    (map-set attestation-lookup
      { attestation-id: new-attestation-id }
      { pump-id: pump-id }
    )
    
    ;; Update operator's pump list
    (match (map-get? operator-pumps { operator: caller })
      existing-data
        (map-set operator-pumps
          { operator: caller }
          { pump-ids: (unwrap-panic (as-max-len? (append (get pump-ids existing-data) pump-id) u100)) }
        )
      (map-set operator-pumps
        { operator: caller }
        { pump-ids: (list pump-id) }
      )
    )
    
    ;; Update counters
    (var-set attestation-counter new-attestation-id)
    (var-set total-pumps-registered (+ (var-get total-pumps-registered) u1))
    
    (ok new-attestation-id)
  )
)

(define-public (verify-attestation (pump-id (string-ascii 64)))
  (let
    (
      (attestation (unwrap! (map-get? pump-attestations { pump-id: pump-id }) err-not-found))
      (caller tx-sender)
    )
    ;; Only authorized verifiers can verify
    (asserts! (is-verifier-authorized caller) err-unauthorized)
    (asserts! (not (get is-locked attestation)) err-attestation-locked)
    
    ;; Update attestation with verifier
    (map-set pump-attestations
      { pump-id: pump-id }
      (merge attestation { verifier: (some caller), is-locked: true })
    )
    
    (ok true)
  )
)

(define-public (add-verifier (verifier principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set authorized-verifiers { verifier: verifier } { is-authorized: true }))
  )
)

(define-public (remove-verifier (verifier principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set authorized-verifiers { verifier: verifier } { is-authorized: false }))
  )
)

