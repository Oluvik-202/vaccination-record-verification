;; title: vaccine-registry
;; version: 1.0.0
;; summary: Registers vaccination data issued by verified clinics
;; description: This contract manages the registration and storage of vaccination records
;;              issued by verified healthcare clinics on the blockchain

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-already-registered (err u102))
(define-constant err-not-found (err u103))
(define-constant err-invalid-data (err u104))
(define-constant err-clinic-not-authorized (err u105))
(define-constant err-record-exists (err u106))

;; Data Variables
(define-data-var clinic-counter uint u0)
(define-data-var vaccination-counter uint u0)

;; Data Maps

;; Stores authorized clinic information
(define-map authorized-clinics
  principal
  {
    clinic-id: uint,
    name: (string-ascii 100),
    license-number: (string-ascii 50),
    authorized: bool,
    registered-at: uint,
    total-vaccinations-issued: uint
  }
)

;; Stores vaccination records
(define-map vaccination-records
  { patient: principal, record-id: uint }
  {
    vaccine-name: (string-ascii 100),
    vaccine-type: (string-ascii 50),
    manufacturer: (string-ascii 100),
    batch-number: (string-ascii 50),
    dose-number: uint,
    total-doses: uint,
    administered-by: principal,
    administered-at: uint,
    clinic-name: (string-ascii 100),
    is-valid: bool
  }
)

;; Maps patient to their vaccination record IDs
(define-map patient-records
  principal
  (list 50 uint)
)

;; Stores clinic statistics
(define-map clinic-stats
  principal
  {
    total-issued: uint,
    last-issuance: uint
  }
)

;; Public Functions

;; Register a new clinic (owner only)
(define-public (register-clinic (clinic principal) (name (string-ascii 100)) (license-number (string-ascii 50)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-none (map-get? authorized-clinics clinic)) err-already-registered)
    (asserts! (> (len name) u0) err-invalid-data)
    (asserts! (> (len license-number) u0) err-invalid-data)
    
    (let
      (
        (new-clinic-id (+ (var-get clinic-counter) u1))
      )
      (map-set authorized-clinics
        clinic
        {
          clinic-id: new-clinic-id,
          name: name,
          license-number: license-number,
          authorized: true,
          registered-at: stacks-block-height,
          total-vaccinations-issued: u0
        }
      )
      (var-set clinic-counter new-clinic-id)
      (ok new-clinic-id)
    )
  )
)

;; Revoke clinic authorization (owner only)
(define-public (revoke-clinic (clinic principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (let
      (
        (clinic-data (unwrap! (map-get? authorized-clinics clinic) err-not-found))
      )
      (map-set authorized-clinics
        clinic
        (merge clinic-data { authorized: false })
      )
      (ok true)
    )
  )
)

;; Issue a vaccination record (authorized clinics only)
(define-public (issue-vaccination 
    (patient principal)
    (vaccine-name (string-ascii 100))
    (vaccine-type (string-ascii 50))
    (manufacturer (string-ascii 100))
    (batch-number (string-ascii 50))
    (dose-number uint)
    (total-doses uint))
  (let
    (
      (clinic-data (unwrap! (map-get? authorized-clinics tx-sender) err-not-authorized))
      (new-record-id (+ (var-get vaccination-counter) u1))
      (current-records (default-to (list) (map-get? patient-records patient)))
    )
    (asserts! (get authorized clinic-data) err-clinic-not-authorized)
    (asserts! (> (len vaccine-name) u0) err-invalid-data)
    (asserts! (> dose-number u0) err-invalid-data)
    (asserts! (>= total-doses dose-number) err-invalid-data)
    
    ;; Store the vaccination record
    (map-set vaccination-records
      { patient: patient, record-id: new-record-id }
      {
        vaccine-name: vaccine-name,
        vaccine-type: vaccine-type,
        manufacturer: manufacturer,
        batch-number: batch-number,
        dose-number: dose-number,
        total-doses: total-doses,
        administered-by: tx-sender,
        administered-at: stacks-block-height,
        clinic-name: (get name clinic-data),
        is-valid: true
      }
    )
    
    ;; Update patient records list
    (map-set patient-records
      patient
      (unwrap! (as-max-len? (append current-records new-record-id) u50) err-invalid-data)
    )
    
    ;; Update clinic statistics
    (map-set authorized-clinics
      tx-sender
      (merge clinic-data { total-vaccinations-issued: (+ (get total-vaccinations-issued clinic-data) u1) })
    )
    
    (var-set vaccination-counter new-record-id)
    (ok new-record-id)
  )
)

;; Invalidate a vaccination record (owner only)
(define-public (invalidate-record (patient principal) (record-id uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (let
      (
        (record (unwrap! (map-get? vaccination-records { patient: patient, record-id: record-id }) err-not-found))
      )
      (map-set vaccination-records
        { patient: patient, record-id: record-id }
        (merge record { is-valid: false })
      )
      (ok true)
    )
  )
)

;; Read-only Functions

;; Check if a clinic is authorized
(define-read-only (is-clinic-authorized (clinic principal))
  (match (map-get? authorized-clinics clinic)
    clinic-data (ok (get authorized clinic-data))
    (ok false)
  )
)

;; Get clinic information
(define-read-only (get-clinic-info (clinic principal))
  (ok (map-get? authorized-clinics clinic))
)

;; Get vaccination record
(define-read-only (get-vaccination-record (patient principal) (record-id uint))
  (ok (map-get? vaccination-records { patient: patient, record-id: record-id }))
)

;; Get all patient record IDs
(define-read-only (get-patient-records (patient principal))
  (ok (default-to (list) (map-get? patient-records patient)))
)

;; Get total number of clinics
(define-read-only (get-total-clinics)
  (ok (var-get clinic-counter))
)

;; Get total number of vaccination records
(define-read-only (get-total-vaccinations)
  (ok (var-get vaccination-counter))
)

;; Verify if a specific vaccination record is valid
(define-read-only (is-record-valid (patient principal) (record-id uint))
  (match (map-get? vaccination-records { patient: patient, record-id: record-id })
    record-data (ok (get is-valid record-data))
    (ok false)
  )
)

