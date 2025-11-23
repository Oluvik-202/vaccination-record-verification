;; title: verification-system
;; version: 1.0.0
;; summary: Allows schools, employers, and travel agencies to verify records
;; description: This contract enables authorized verifiers to check and validate
;;              vaccination records without compromising patient privacy

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-authorized (err u201))
(define-constant err-already-registered (err u202))
(define-constant err-not-found (err u203))
(define-constant err-invalid-data (err u204))
(define-constant err-verifier-not-active (err u205))
(define-constant err-invalid-record (err u206))
(define-constant err-access-denied (err u207))

;; Verifier Types
(define-constant verifier-type-school "school")
(define-constant verifier-type-employer "employer")
(define-constant verifier-type-travel "travel-agency")
(define-constant verifier-type-healthcare "healthcare")
(define-constant verifier-type-government "government")

;; Data Variables
(define-data-var verifier-counter uint u0)
(define-data-var verification-counter uint u0)

;; Data Maps

;; Stores registered verifier information
(define-map registered-verifiers
  principal
  {
    verifier-id: uint,
    organization-name: (string-ascii 100),
    verifier-type: (string-ascii 50),
    is-active: bool,
    registered-at: uint,
    total-verifications: uint,
    contact-info: (string-ascii 100)
  }
)

;; Stores verification logs
(define-map verification-logs
  uint
  {
    verifier: principal,
    patient: principal,
    record-id: uint,
    verified-at: uint,
    verification-result: bool,
    purpose: (string-ascii 100)
  }
)

;; Stores patient consent for verifiers
(define-map patient-consent
  { patient: principal, verifier: principal }
  {
    granted: bool,
    granted-at: uint,
    expires-at: uint,
    scope: (string-ascii 100)
  }
)

;; Tracks verifier activity
(define-map verifier-activity
  principal
  {
    last-verification: uint,
    total-successful: uint,
    total-failed: uint
  }
)

;; Stores verification statistics
(define-map verification-stats
  { year: uint, month: uint }
  {
    total-verifications: uint,
    unique-verifiers: uint,
    unique-patients: uint
  }
)

;; Public Functions

;; Register a new verifier
(define-public (register-verifier 
    (organization-name (string-ascii 100)) 
    (verifier-type (string-ascii 50))
    (contact-info (string-ascii 100)))
  (begin
    (asserts! (is-none (map-get? registered-verifiers tx-sender)) err-already-registered)
    (asserts! (> (len organization-name) u0) err-invalid-data)
    (asserts! (> (len verifier-type) u0) err-invalid-data)
    
    (let
      (
        (new-verifier-id (+ (var-get verifier-counter) u1))
      )
      (map-set registered-verifiers
        tx-sender
        {
          verifier-id: new-verifier-id,
          organization-name: organization-name,
          verifier-type: verifier-type,
          is-active: true,
          registered-at: stacks-block-height,
          total-verifications: u0,
          contact-info: contact-info
        }
      )
      (var-set verifier-counter new-verifier-id)
      (ok new-verifier-id)
    )
  )
)

;; Deactivate a verifier (owner only)
(define-public (deactivate-verifier (verifier principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (let
      (
        (verifier-data (unwrap! (map-get? registered-verifiers verifier) err-not-found))
      )
      (map-set registered-verifiers
        verifier
        (merge verifier-data { is-active: false })
      )
      (ok true)
    )
  )
)

;; Grant consent to a verifier
(define-public (grant-consent 
    (verifier principal) 
    (duration uint)
    (scope (string-ascii 100)))
  (let
    (
      (verifier-data (unwrap! (map-get? registered-verifiers verifier) err-not-found))
    )
    (asserts! (get is-active verifier-data) err-verifier-not-active)
    (asserts! (> duration u0) err-invalid-data)
    
    (map-set patient-consent
      { patient: tx-sender, verifier: verifier }
      {
        granted: true,
        granted-at: stacks-block-height,
        expires-at: (+ stacks-block-height duration),
        scope: scope
      }
    )
    (ok true)
  )
)

;; Revoke consent from a verifier
(define-public (revoke-consent (verifier principal))
  (begin
    (map-set patient-consent
      { patient: tx-sender, verifier: verifier }
      {
        granted: false,
        granted-at: stacks-block-height,
        expires-at: u0,
        scope: ""
      }
    )
    (ok true)
  )
)

;; Verify a vaccination record
(define-public (verify-record 
    (patient principal) 
    (record-id uint)
    (purpose (string-ascii 100)))
  (let
    (
      (verifier-data (unwrap! (map-get? registered-verifiers tx-sender) err-not-authorized))
      (consent-data (unwrap! (map-get? patient-consent { patient: patient, verifier: tx-sender }) err-access-denied))
      (new-verification-id (+ (var-get verification-counter) u1))
      (current-activity (default-to 
        { last-verification: u0, total-successful: u0, total-failed: u0 }
        (map-get? verifier-activity tx-sender)))
    )
    (asserts! (get is-active verifier-data) err-verifier-not-active)
    (asserts! (get granted consent-data) err-access-denied)
    (asserts! (>= (get expires-at consent-data) stacks-block-height) err-access-denied)
    
    ;; Log the verification
    (map-set verification-logs
      new-verification-id
      {
        verifier: tx-sender,
        patient: patient,
        record-id: record-id,
        verified-at: stacks-block-height,
        verification-result: true,
        purpose: purpose
      }
    )
    
    ;; Update verifier statistics
    (map-set registered-verifiers
      tx-sender
      (merge verifier-data { total-verifications: (+ (get total-verifications verifier-data) u1) })
    )
    
    ;; Update activity
    (map-set verifier-activity
      tx-sender
      {
        last-verification: stacks-block-height,
        total-successful: (+ (get total-successful current-activity) u1),
        total-failed: (get total-failed current-activity)
      }
    )
    
    (var-set verification-counter new-verification-id)
    (ok new-verification-id)
  )
)

;; Update verifier contact information
(define-public (update-contact-info (new-contact (string-ascii 100)))
  (let
    (
      (verifier-data (unwrap! (map-get? registered-verifiers tx-sender) err-not-found))
    )
    (asserts! (> (len new-contact) u0) err-invalid-data)
    (map-set registered-verifiers
      tx-sender
      (merge verifier-data { contact-info: new-contact })
    )
    (ok true)
  )
)

;; Read-only Functions

;; Check if a verifier is registered and active
(define-read-only (is-verifier-active (verifier principal))
  (match (map-get? registered-verifiers verifier)
    verifier-data (ok (get is-active verifier-data))
    (ok false)
  )
)

;; Get verifier information
(define-read-only (get-verifier-info (verifier principal))
  (ok (map-get? registered-verifiers verifier))
)

;; Get verification log
(define-read-only (get-verification-log (verification-id uint))
  (ok (map-get? verification-logs verification-id))
)

;; Check if patient has granted consent to verifier
(define-read-only (has-consent (patient principal) (verifier principal))
  (match (map-get? patient-consent { patient: patient, verifier: verifier })
    consent-data 
    (ok (and 
      (get granted consent-data)
      (>= (get expires-at consent-data) stacks-block-height)
    ))
    (ok false)
  )
)

;; Get patient consent details
(define-read-only (get-consent-details (patient principal) (verifier principal))
  (ok (map-get? patient-consent { patient: patient, verifier: verifier }))
)

;; Get verifier activity
(define-read-only (get-verifier-activity (verifier principal))
  (ok (map-get? verifier-activity verifier))
)

;; Get total number of verifiers
(define-read-only (get-total-verifiers)
  (ok (var-get verifier-counter))
)

;; Get total number of verifications
(define-read-only (get-total-verifications)
  (ok (var-get verification-counter))
)

;; Check if verifier type is valid
(define-read-only (is-valid-verifier-type (vtype (string-ascii 50)))
  (ok (or
    (is-eq vtype verifier-type-school)
    (or
      (is-eq vtype verifier-type-employer)
      (or
        (is-eq vtype verifier-type-travel)
        (or
          (is-eq vtype verifier-type-healthcare)
          (is-eq vtype verifier-type-government)
        )
      )
    )
  ))
)

