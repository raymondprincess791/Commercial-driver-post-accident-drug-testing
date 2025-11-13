;; Post-Accident Testing Coordinator Smart Contract
;; Coordinates immediate testing, documents accident details, ensures timely collection,
;; reports results, and maintains DOT compliance for commercial drivers

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-deadline-passed (err u105))
(define-constant err-invalid-result (err u106))

;; Test result types
(define-constant test-result-pending u0)
(define-constant test-result-negative u1)
(define-constant test-result-positive u2)
(define-constant test-result-inconclusive u3)

;; Accident severity levels
(define-constant severity-minor u1)
(define-constant severity-moderate u2)
(define-constant severity-major u3)
(define-constant severity-fatal u4)

;; Testing timeframes (in blocks, approximating hours)
(define-constant alcohol-test-window u480)  ;; ~8 hours
(define-constant drug-test-window u1920)    ;; ~32 hours

;; Data Variables
(define-data-var accident-nonce uint u0)
(define-data-var test-nonce uint u0)
(define-data-var facility-nonce uint u0)

;; Data Maps

;; Accident records
(define-map accidents
  { accident-id: uint }
  {
    driver: principal,
    company: principal,
    accident-block: uint,
    location: (string-ascii 256),
    severity: uint,
    requires-alcohol-test: bool,
    requires-drug-test: bool,
    fatality-involved: bool,
    citation-issued: bool,
    description: (string-ascii 512)
  }
)

;; Test records
(define-map test-records
  { test-id: uint }
  {
    accident-id: uint,
    driver: principal,
    test-type: (string-ascii 20),
    facility-id: uint,
    scheduled-block: uint,
    collection-block: (optional uint),
    result: uint,
    result-block: (optional uint),
    chain-of-custody: (string-ascii 256),
    collector: (optional principal)
  }
)

;; Testing facilities
(define-map testing-facilities
  { facility-id: uint }
  {
    name: (string-ascii 128),
    location: (string-ascii 256),
    certification-number: (string-ascii 64),
    authorized: bool,
    registered-by: principal
  }
)

;; Driver testing history
(define-map driver-test-history
  { driver: principal, test-id: uint }
  { accident-id: uint, test-type: (string-ascii 20), result: uint }
)

;; Company compliance tracking
(define-map company-compliance
  { company: principal, accident-id: uint }
  { compliant: bool, notes: (string-ascii 256) }
)

;; Authorized personnel (collectors, facility staff)
(define-map authorized-personnel
  { personnel: principal }
  { role: (string-ascii 32), facility-id: (optional uint), active: bool }
)

;; Read-only functions

(define-read-only (get-accident (accident-id uint))
  (map-get? accidents { accident-id: accident-id })
)

(define-read-only (get-test-record (test-id uint))
  (map-get? test-records { test-id: test-id })
)

(define-read-only (get-facility (facility-id uint))
  (map-get? testing-facilities { facility-id: facility-id })
)

(define-read-only (get-driver-test (driver principal) (test-id uint))
  (map-get? driver-test-history { driver: driver, test-id: test-id })
)

(define-read-only (get-company-compliance (company principal) (accident-id uint))
  (map-get? company-compliance { company: company, accident-id: accident-id })
)

(define-read-only (is-authorized-personnel (personnel principal))
  (default-to 
    { role: "", facility-id: none, active: false }
    (map-get? authorized-personnel { personnel: personnel })
  )
)

(define-read-only (check-test-deadline (test-id uint))
  (let
    (
      (test (unwrap! (map-get? test-records { test-id: test-id }) err-not-found))
      (scheduled-block (get scheduled-block test))
      (test-type (get test-type test))
      (deadline (if (is-eq test-type "alcohol")
                    (+ scheduled-block alcohol-test-window)
                    (+ scheduled-block drug-test-window)))
    )
    (ok { deadline: deadline, is-compliant: (<= block-height deadline) })
  )
)

(define-read-only (get-accident-nonce)
  (var-get accident-nonce)
)

(define-read-only (get-test-nonce)
  (var-get test-nonce)
)

(define-read-only (get-facility-nonce)
  (var-get facility-nonce)
)

;; Public functions

;; Register a new accident
(define-public (register-accident
  (driver principal)
  (company principal)
  (location (string-ascii 256))
  (severity uint)
  (requires-alcohol-test bool)
  (requires-drug-test bool)
  (fatality-involved bool)
  (citation-issued bool)
  (description (string-ascii 512))
  )
  (let
    (
      (accident-id (+ (var-get accident-nonce) u1))
    )
    (asserts! (or (is-eq tx-sender contract-owner) (is-eq tx-sender company)) err-unauthorized)
    (asserts! (<= severity severity-fatal) err-invalid-status)
    
    (map-set accidents
      { accident-id: accident-id }
      {
        driver: driver,
        company: company,
        accident-block: block-height,
        location: location,
        severity: severity,
        requires-alcohol-test: requires-alcohol-test,
        requires-drug-test: requires-drug-test,
        fatality-involved: fatality-involved,
        citation-issued: citation-issued,
        description: description
      }
    )
    
    (var-set accident-nonce accident-id)
    (ok accident-id)
  )
)

;; Schedule a drug/alcohol test
(define-public (schedule-test
  (accident-id uint)
  (driver principal)
  (test-type (string-ascii 20))
  (facility-id uint)
  (chain-of-custody (string-ascii 256))
  )
  (let
    (
      (test-id (+ (var-get test-nonce) u1))
      (accident (unwrap! (map-get? accidents { accident-id: accident-id }) err-not-found))
      (facility (unwrap! (map-get? testing-facilities { facility-id: facility-id }) err-not-found))
    )
    (asserts! (is-eq driver (get driver accident)) err-unauthorized)
    (asserts! (get authorized facility) err-unauthorized)
    
    (map-set test-records
      { test-id: test-id }
      {
        accident-id: accident-id,
        driver: driver,
        test-type: test-type,
        facility-id: facility-id,
        scheduled-block: block-height,
        collection-block: none,
        result: test-result-pending,
        result-block: none,
        chain-of-custody: chain-of-custody,
        collector: none
      }
    )
    
    (var-set test-nonce test-id)
    (ok test-id)
  )
)

;; Record specimen collection
(define-public (record-collection
  (test-id uint)
  (collector principal)
  )
  (let
    (
      (test (unwrap! (map-get? test-records { test-id: test-id }) err-not-found))
      (personnel (unwrap! (map-get? authorized-personnel { personnel: collector }) err-unauthorized))
    )
    (asserts! (get active personnel) err-unauthorized)
    (asserts! (is-none (get collection-block test)) err-already-exists)
    
    (map-set test-records
      { test-id: test-id }
      (merge test {
        collection-block: (some block-height),
        collector: (some collector)
      })
    )
    
    (ok true)
  )
)

;; Submit test results
(define-public (submit-test-result
  (test-id uint)
  (result uint)
  )
  (let
    (
      (test (unwrap! (map-get? test-records { test-id: test-id }) err-not-found))
      (personnel (unwrap! (map-get? authorized-personnel { personnel: tx-sender }) err-unauthorized))
    )
    (asserts! (get active personnel) err-unauthorized)
    (asserts! (is-some (get collection-block test)) err-invalid-status)
    (asserts! (<= result test-result-inconclusive) err-invalid-result)
    
    (map-set test-records
      { test-id: test-id }
      (merge test {
        result: result,
        result-block: (some block-height)
      })
    )
    
    ;; Update driver test history
    (map-set driver-test-history
      { driver: (get driver test), test-id: test-id }
      { accident-id: (get accident-id test), test-type: (get test-type test), result: result }
    )
    
    (ok true)
  )
)

;; Register a testing facility
(define-public (register-facility
  (name (string-ascii 128))
  (location (string-ascii 256))
  (certification-number (string-ascii 64))
  )
  (let
    (
      (facility-id (+ (var-get facility-nonce) u1))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set testing-facilities
      { facility-id: facility-id }
      {
        name: name,
        location: location,
        certification-number: certification-number,
        authorized: true,
        registered-by: tx-sender
      }
    )
    
    (var-set facility-nonce facility-id)
    (ok facility-id)
  )
)

;; Authorize personnel (collectors, lab technicians)
(define-public (authorize-personnel
  (personnel principal)
  (role (string-ascii 32))
  (facility-id (optional uint))
  )
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set authorized-personnel
      { personnel: personnel }
      { role: role, facility-id: facility-id, active: true }
    )
    
    (ok true)
  )
)

;; Revoke personnel authorization
(define-public (revoke-personnel-authorization (personnel principal))
  (let
    (
      (current (unwrap! (map-get? authorized-personnel { personnel: personnel }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set authorized-personnel
      { personnel: personnel }
      (merge current { active: false })
    )
    
    (ok true)
  )
)

;; Update company compliance status
(define-public (update-compliance-status
  (company principal)
  (accident-id uint)
  (compliant bool)
  (notes (string-ascii 256))
  )
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-some (map-get? accidents { accident-id: accident-id })) err-not-found)
    
    (map-set company-compliance
      { company: company, accident-id: accident-id }
      { compliant: compliant, notes: notes }
    )
    
    (ok true)
  )
)

;; Revoke facility authorization
(define-public (revoke-facility-authorization (facility-id uint))
  (let
    (
      (facility (unwrap! (map-get? testing-facilities { facility-id: facility-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set testing-facilities
      { facility-id: facility-id }
      (merge facility { authorized: false })
    )
    
    (ok true)
  )
)


;; title: post-accident-testing-coordinator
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

