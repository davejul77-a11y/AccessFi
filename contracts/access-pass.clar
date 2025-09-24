;; AccessFi Access Pass Contract
;; Issues and manages digital disability access passes

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_PASS_NOT_FOUND (err u101))
(define-constant ERR_PASS_EXPIRED (err u102))
(define-constant ERR_INVALID_APPLICATION (err u103))
(define-constant ERR_ALREADY_HAS_PASS (err u104))
(define-constant ERR_ISSUER_NOT_AUTHORIZED (err u105))
(define-constant ERR_PASS_SUSPENDED (err u106))
(define-constant ERR_INVALID_ACCOMMODATION (err u107))

;; Data Variables
(define-data-var contract-owner principal CONTRACT_OWNER)
(define-data-var next-pass-id uint u1)
(define-data-var total-passes-issued uint u0)
(define-data-var system-paused bool false)

;; Data Maps

;; Access pass records
(define-map access-passes
    { pass-id: uint }
    {
        holder: principal,
        issuer: principal,
        disability-type: (string-ascii 50),
        accommodations: (list 10 (string-ascii 100)),
        issue-date: uint,
        expiry-date: uint,
        is-active: bool,
        verification-hash: (buff 32),
        renewal-count: uint
    }
)

;; Pass holder information
(define-map pass-holders
    { holder: principal }
    {
        current-pass-id: uint,
        total-passes: uint,
        first-issue-date: uint,
        last-renewal-date: uint,
        accommodation-history: (list 20 (string-ascii 100))
    }
)

;; Authorized issuers (healthcare providers, government agencies)
(define-map authorized-issuers
    { issuer: principal }
    {
        is-authorized: bool,
        issuer-type: (string-ascii 50),
        license-number: (string-ascii 100),
        verification-date: uint,
        passes-issued: uint
    }
)

;; Pass applications
(define-map pass-applications
    { application-id: uint }
    {
        applicant: principal,
        disability-type: (string-ascii 50),
        requested-accommodations: (list 10 (string-ascii 100)),
        medical-documentation: (string-ascii 200),
        application-date: uint,
        status: (string-ascii 20),
        reviewing-issuer: (optional principal)
    }
)

;; Accommodation usage tracking
(define-map accommodation-usage
    { pass-id: uint, accommodation-type: (string-ascii 100) }
    {
        usage-count: uint,
        last-used: uint,
        location-history: (list 50 (string-ascii 100))
    }
)

;; Application counter
(define-data-var next-application-id uint u1)

;; Read-only functions

;; Get access pass information
(define-read-only (get-access-pass (pass-id uint))
    (map-get? access-passes { pass-id: pass-id })
)

;; Get pass holder information
(define-read-only (get-pass-holder (holder principal))
    (map-get? pass-holders { holder: holder })
)

;; Get issuer authorization status
(define-read-only (get-issuer-status (issuer principal))
    (map-get? authorized-issuers { issuer: issuer })
)

;; Check if pass is valid and active
(define-read-only (is-pass-valid (pass-id uint))
    (match (map-get? access-passes { pass-id: pass-id })
        pass-info
            (and
                (get is-active pass-info)
                (> (get expiry-date pass-info) stacks-block-height)
                (not (var-get system-paused))
            )
        false
    )
)

;; Verify pass holder identity
(define-read-only (verify-pass-holder (pass-id uint) (holder principal))
    (match (map-get? access-passes { pass-id: pass-id })
        pass-info
            (is-eq (get holder pass-info) holder)
        false
    )
)

;; Get accommodation usage
(define-read-only (get-accommodation-usage (pass-id uint) (accommodation-type (string-ascii 100)))
    (map-get? accommodation-usage { pass-id: pass-id, accommodation-type: accommodation-type })
)

;; Get application status
(define-read-only (get-application (application-id uint))
    (map-get? pass-applications { application-id: application-id })
)

;; Get contract statistics
(define-read-only (get-contract-stats)
    {
        total-passes: (var-get total-passes-issued),
        next-pass-id: (var-get next-pass-id),
        next-application-id: (var-get next-application-id),
        system-paused: (var-get system-paused)
    }
)

;; Public functions

;; Authorize issuer
(define-public (authorize-issuer (issuer principal) (issuer-type (string-ascii 50)) (license-number (string-ascii 100)))
    (begin
        (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_UNAUTHORIZED)
        (map-set authorized-issuers
            { issuer: issuer }
            {
                is-authorized: true,
                issuer-type: issuer-type,
                license-number: license-number,
                verification-date: stacks-block-height,
                passes-issued: u0
            }
        )
        (ok true)
    )
)

;; Submit pass application
(define-public (submit-application (disability-type (string-ascii 50)) (accommodations (list 10 (string-ascii 100))) (medical-docs (string-ascii 200)))
    (let
        (
            (application-id (var-get next-application-id))
            (existing-holder (map-get? pass-holders { holder: tx-sender }))
        )
        (asserts! (is-none existing-holder) ERR_ALREADY_HAS_PASS)
        (asserts! (not (var-get system-paused)) ERR_UNAUTHORIZED)
        
        (map-set pass-applications
            { application-id: application-id }
            {
                applicant: tx-sender,
                disability-type: disability-type,
                requested-accommodations: accommodations,
                medical-documentation: medical-docs,
                application-date: stacks-block-height,
                status: "pending",
                reviewing-issuer: none
            }
        )
        
        (var-set next-application-id (+ application-id u1))
        (ok application-id)
    )
)

;; Issue access pass (by authorized issuer)
(define-public (issue-pass (application-id uint) (verification-hash (buff 32)) (validity-blocks uint))
    (let
        (
            (pass-id (var-get next-pass-id))
            (application (unwrap! (map-get? pass-applications { application-id: application-id }) ERR_INVALID_APPLICATION))
            (issuer-info (unwrap! (map-get? authorized-issuers { issuer: tx-sender }) ERR_ISSUER_NOT_AUTHORIZED))
            (expiry-date (+ stacks-block-height validity-blocks))
        )
        (asserts! (get is-authorized issuer-info) ERR_ISSUER_NOT_AUTHORIZED)
        (asserts! (is-eq (get status application) "pending") ERR_INVALID_APPLICATION)
        (asserts! (not (var-get system-paused)) ERR_UNAUTHORIZED)
        
        ;; Create access pass
        (map-set access-passes
            { pass-id: pass-id }
            {
                holder: (get applicant application),
                issuer: tx-sender,
                disability-type: (get disability-type application),
                accommodations: (get requested-accommodations application),
                issue-date: stacks-block-height,
                expiry-date: expiry-date,
                is-active: true,
                verification-hash: verification-hash,
                renewal-count: u0
            }
        )
        
        ;; Update pass holder record
        (map-set pass-holders
            { holder: (get applicant application) }
            {
                current-pass-id: pass-id,
                total-passes: u1,
                first-issue-date: stacks-block-height,
                last-renewal-date: stacks-block-height,
                accommodation-history: (get requested-accommodations application)
            }
        )
        
        ;; Update application status
        (map-set pass-applications
            { application-id: application-id }
            (merge application { status: "approved", reviewing-issuer: (some tx-sender) })
        )
        
        ;; Update issuer stats
        (map-set authorized-issuers
            { issuer: tx-sender }
            (merge issuer-info { passes-issued: (+ (get passes-issued issuer-info) u1) })
        )
        
        (var-set next-pass-id (+ pass-id u1))
        (var-set total-passes-issued (+ (var-get total-passes-issued) u1))
        (ok pass-id)
    )
)

;; Renew access pass
(define-public (renew-pass (pass-id uint) (new-verification-hash (buff 32)) (validity-blocks uint))
    (let
        (
            (pass-info (unwrap! (map-get? access-passes { pass-id: pass-id }) ERR_PASS_NOT_FOUND))
            (issuer-info (unwrap! (map-get? authorized-issuers { issuer: tx-sender }) ERR_ISSUER_NOT_AUTHORIZED))
            (holder-info (unwrap! (map-get? pass-holders { holder: (get holder pass-info) }) ERR_PASS_NOT_FOUND))
            (new-expiry (+ stacks-block-height validity-blocks))
        )
        (asserts! (get is-authorized issuer-info) ERR_ISSUER_NOT_AUTHORIZED)
        (asserts! (get is-active pass-info) ERR_PASS_SUSPENDED)
        (asserts! (not (var-get system-paused)) ERR_UNAUTHORIZED)
        
        ;; Update pass with new expiry and verification
        (map-set access-passes
            { pass-id: pass-id }
            (merge pass-info
                {
                    expiry-date: new-expiry,
                    verification-hash: new-verification-hash,
                    renewal-count: (+ (get renewal-count pass-info) u1)
                }
            )
        )
        
        ;; Update holder record
        (map-set pass-holders
            { holder: (get holder pass-info) }
            (merge holder-info
                {
                    total-passes: (+ (get total-passes holder-info) u1),
                    last-renewal-date: stacks-block-height
                }
            )
        )
        
        (ok true)
    )
)

;; Record accommodation usage
(define-public (use-accommodation (pass-id uint) (accommodation-type (string-ascii 100)) (location (string-ascii 100)))
    (let
        (
            (pass-info (unwrap! (map-get? access-passes { pass-id: pass-id }) ERR_PASS_NOT_FOUND))
            (current-usage (default-to
                { usage-count: u0, last-used: u0, location-history: (list) }
                (map-get? accommodation-usage { pass-id: pass-id, accommodation-type: accommodation-type })
            ))
        )
        (asserts! (is-pass-valid pass-id) ERR_PASS_EXPIRED)
        (asserts! (is-eq (get holder pass-info) tx-sender) ERR_UNAUTHORIZED)
        
        (map-set accommodation-usage
            { pass-id: pass-id, accommodation-type: accommodation-type }
            {
                usage-count: (+ (get usage-count current-usage) u1),
                last-used: stacks-block-height,
                location-history: (unwrap! (as-max-len? (append (get location-history current-usage) location) u50) ERR_INVALID_ACCOMMODATION)
            }
        )
        (ok true)
    )
)

;; Suspend pass (emergency)
(define-public (suspend-pass (pass-id uint))
    (let
        (
            (pass-info (unwrap! (map-get? access-passes { pass-id: pass-id }) ERR_PASS_NOT_FOUND))
        )
        (asserts! (or (is-eq tx-sender (var-get contract-owner)) (is-eq tx-sender (get issuer pass-info))) ERR_UNAUTHORIZED)
        
        (map-set access-passes
            { pass-id: pass-id }
            (merge pass-info { is-active: false })
        )
        (ok true)
    )
)

;; Toggle system pause
(define-public (toggle-system-pause)
    (begin
        (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_UNAUTHORIZED)
        (var-set system-paused (not (var-get system-paused)))
        (ok (var-get system-paused))
    )
)

