;; AccessFi Support Services Contract
;; Manages network of verified service providers and coordinates support services

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_SERVICE_NOT_FOUND (err u201))
(define-constant ERR_PROVIDER_NOT_VERIFIED (err u202))
(define-constant ERR_REQUEST_NOT_FOUND (err u203))
(define-constant ERR_INVALID_SERVICE_TYPE (err u204))
(define-constant ERR_SERVICE_UNAVAILABLE (err u205))
(define-constant ERR_INSUFFICIENT_FUNDS (err u206))
(define-constant ERR_ALREADY_REGISTERED (err u207))
(define-constant ERR_INVALID_RATING (err u208))

;; Data Variables
(define-data-var contract-owner principal CONTRACT_OWNER)
(define-data-var next-service-id uint u1)
(define-data-var next-request-id uint u1)
(define-data-var total-services-provided uint u0)
(define-data-var service-fund-balance uint u0)

;; Data Maps

;; Service providers
(define-map service-providers
    { provider: principal }
    {
        is-verified: bool,
        provider-type: (string-ascii 50),
        license-info: (string-ascii 100),
        services-offered: (list 20 (string-ascii 100)),
        registration-date: uint,
        total-services: uint,
        rating-sum: uint,
        rating-count: uint,
        is-active: bool
    }
)

;; Available services
(define-map support-services
    { service-id: uint }
    {
        provider: principal,
        service-type: (string-ascii 50),
        service-name: (string-ascii 200),
        description: (string-ascii 500),
        cost: uint,
        duration-minutes: uint,
        availability-hours: (string-ascii 100),
        location: (string-ascii 200),
        is-available: bool,
        accessibility-features: (list 10 (string-ascii 100))
    }
)

;; Service requests
(define-map service-requests
    { request-id: uint }
    {
        requester: principal,
        service-id: uint,
        provider: principal,
        request-date: uint,
        requested-datetime: uint,
        status: (string-ascii 20),
        special-requirements: (string-ascii 300),
        cost-estimate: uint,
        completion-date: (optional uint)
    }
)

;; Service reviews and ratings
(define-map service-reviews
    { request-id: uint }
    {
        reviewer: principal,
        provider: principal,
        service-id: uint,
        rating: uint,
        review-text: (string-ascii 500),
        accessibility-rating: uint,
        review-date: uint,
        is-verified: bool
    }
)

;; Resource allocations for funding services
(define-map resource-allocations
    { allocation-id: uint }
    {
        recipient: principal,
        amount: uint,
        purpose: (string-ascii 200),
        allocation-date: uint,
        status: (string-ascii 20),
        approved-by: (optional principal)
    }
)

;; Service categories
(define-map service-categories
    { category: (string-ascii 50) }
    {
        description: (string-ascii 200),
        active-services: uint,
        total-requests: uint,
        average-cost: uint
    }
)

;; Allocation counter
(define-data-var next-allocation-id uint u1)

;; Read-only functions

;; Get service provider information
(define-read-only (get-service-provider (provider principal))
    (map-get? service-providers { provider: provider })
)

;; Get service details
(define-read-only (get-service (service-id uint))
    (map-get? support-services { service-id: service-id })
)

;; Get service request
(define-read-only (get-service-request (request-id uint))
    (map-get? service-requests { request-id: request-id })
)

;; Get service review
(define-read-only (get-service-review (request-id uint))
    (map-get? service-reviews { request-id: request-id })
)

;; Check if provider is verified
(define-read-only (is-provider-verified (provider principal))
    (match (map-get? service-providers { provider: provider })
        provider-info
            (and (get is-verified provider-info) (get is-active provider-info))
        false
    )
)

;; Get provider rating
(define-read-only (get-provider-rating (provider principal))
    (match (map-get? service-providers { provider: provider })
        provider-info
            (if (> (get rating-count provider-info) u0)
                (some (/ (get rating-sum provider-info) (get rating-count provider-info)))
                none
            )
        none
    )
)

;; Get service category stats
(define-read-only (get-category-stats (category (string-ascii 50)))
    (map-get? service-categories { category: category })
)

;; Get contract statistics
(define-read-only (get-contract-stats)
    {
        total-services: (var-get total-services-provided),
        next-service-id: (var-get next-service-id),
        next-request-id: (var-get next-request-id),
        fund-balance: (var-get service-fund-balance)
    }
)

;; Public functions

;; Register service provider
(define-public (register-provider (provider-type (string-ascii 50)) (license-info (string-ascii 100)) (services (list 20 (string-ascii 100))))
    (let
        (
            (existing-provider (map-get? service-providers { provider: tx-sender }))
        )
        (asserts! (is-none existing-provider) ERR_ALREADY_REGISTERED)
        
        (map-set service-providers
            { provider: tx-sender }
            {
                is-verified: false,
                provider-type: provider-type,
                license-info: license-info,
                services-offered: services,
                registration-date: stacks-block-height,
                total-services: u0,
                rating-sum: u0,
                rating-count: u0,
                is-active: true
            }
        )
        (ok true)
    )
)

;; Verify service provider (admin only)
(define-public (verify-provider (provider principal))
    (let
        (
            (provider-info (unwrap! (map-get? service-providers { provider: provider }) ERR_SERVICE_NOT_FOUND))
        )
        (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_UNAUTHORIZED)
        
        (map-set service-providers
            { provider: provider }
            (merge provider-info { is-verified: true })
        )
        (ok true)
    )
)

;; Add service offering
(define-public (add-service (service-type (string-ascii 50)) (service-name (string-ascii 200)) (description (string-ascii 500)) (cost uint) (duration uint) (availability (string-ascii 100)) (location (string-ascii 200)) (features (list 10 (string-ascii 100))))
    (let
        (
            (service-id (var-get next-service-id))
            (provider-info (unwrap! (map-get? service-providers { provider: tx-sender }) ERR_PROVIDER_NOT_VERIFIED))
        )
        (asserts! (get is-verified provider-info) ERR_PROVIDER_NOT_VERIFIED)
        (asserts! (get is-active provider-info) ERR_PROVIDER_NOT_VERIFIED)
        
        (map-set support-services
            { service-id: service-id }
            {
                provider: tx-sender,
                service-type: service-type,
                service-name: service-name,
                description: description,
                cost: cost,
                duration-minutes: duration,
                availability-hours: availability,
                location: location,
                is-available: true,
                accessibility-features: features
            }
        )
        
        ;; Update category stats
        (let
            (
                (category-stats (default-to
                    { description: "", active-services: u0, total-requests: u0, average-cost: u0 }
                    (map-get? service-categories { category: service-type })
                ))
            )
            (map-set service-categories
                { category: service-type }
                (merge category-stats { active-services: (+ (get active-services category-stats) u1) })
            )
        )
        
        (var-set next-service-id (+ service-id u1))
        (ok service-id)
    )
)

;; Request service
(define-public (request-service (service-id uint) (requested-datetime uint) (special-requirements (string-ascii 300)))
    (let
        (
            (request-id (var-get next-request-id))
            (service-info (unwrap! (map-get? support-services { service-id: service-id }) ERR_SERVICE_NOT_FOUND))
        )
        (asserts! (get is-available service-info) ERR_SERVICE_UNAVAILABLE)
        
        (map-set service-requests
            { request-id: request-id }
            {
                requester: tx-sender,
                service-id: service-id,
                provider: (get provider service-info),
                request-date: stacks-block-height,
                requested-datetime: requested-datetime,
                status: "pending",
                special-requirements: special-requirements,
                cost-estimate: (get cost service-info),
                completion-date: none
            }
        )
        
        ;; Update category request count
        (let
            (
                (category-stats (unwrap! (map-get? service-categories { category: (get service-type service-info) }) ERR_INVALID_SERVICE_TYPE))
            )
            (map-set service-categories
                { category: (get service-type service-info) }
                (merge category-stats { total-requests: (+ (get total-requests category-stats) u1) })
            )
        )
        
        (var-set next-request-id (+ request-id u1))
        (ok request-id)
    )
)

;; Accept service request (provider)
(define-public (accept-request (request-id uint))
    (let
        (
            (request-info (unwrap! (map-get? service-requests { request-id: request-id }) ERR_REQUEST_NOT_FOUND))
        )
        (asserts! (is-eq tx-sender (get provider request-info)) ERR_UNAUTHORIZED)
        (asserts! (is-eq (get status request-info) "pending") ERR_REQUEST_NOT_FOUND)
        
        (map-set service-requests
            { request-id: request-id }
            (merge request-info { status: "accepted" })
        )
        (ok true)
    )
)

;; Complete service (provider)
(define-public (complete-service (request-id uint))
    (let
        (
            (request-info (unwrap! (map-get? service-requests { request-id: request-id }) ERR_REQUEST_NOT_FOUND))
            (provider-info (unwrap! (map-get? service-providers { provider: tx-sender }) ERR_PROVIDER_NOT_VERIFIED))
        )
        (asserts! (is-eq tx-sender (get provider request-info)) ERR_UNAUTHORIZED)
        (asserts! (is-eq (get status request-info) "accepted") ERR_REQUEST_NOT_FOUND)
        
        ;; Mark service as completed
        (map-set service-requests
            { request-id: request-id }
            (merge request-info 
                { 
                    status: "completed",
                    completion-date: (some stacks-block-height)
                }
            )
        )
        
        ;; Update provider stats
        (map-set service-providers
            { provider: tx-sender }
            (merge provider-info { total-services: (+ (get total-services provider-info) u1) })
        )
        
        (var-set total-services-provided (+ (var-get total-services-provided) u1))
        (ok true)
    )
)

;; Submit service review
(define-public (submit-review (request-id uint) (rating uint) (review-text (string-ascii 500)) (accessibility-rating uint))
    (let
        (
            (request-info (unwrap! (map-get? service-requests { request-id: request-id }) ERR_REQUEST_NOT_FOUND))
            (provider-info (unwrap! (map-get? service-providers { provider: (get provider request-info) }) ERR_PROVIDER_NOT_VERIFIED))
        )
        (asserts! (is-eq tx-sender (get requester request-info)) ERR_UNAUTHORIZED)
        (asserts! (is-eq (get status request-info) "completed") ERR_REQUEST_NOT_FOUND)
        (asserts! (and (<= rating u5) (>= rating u1)) ERR_INVALID_RATING)
        (asserts! (and (<= accessibility-rating u5) (>= accessibility-rating u1)) ERR_INVALID_RATING)
        
        ;; Create review
        (map-set service-reviews
            { request-id: request-id }
            {
                reviewer: tx-sender,
                provider: (get provider request-info),
                service-id: (get service-id request-info),
                rating: rating,
                review-text: review-text,
                accessibility-rating: accessibility-rating,
                review-date: stacks-block-height,
                is-verified: true
            }
        )
        
        ;; Update provider rating
        (map-set service-providers
            { provider: (get provider request-info) }
            (merge provider-info
                {
                    rating-sum: (+ (get rating-sum provider-info) rating),
                    rating-count: (+ (get rating-count provider-info) u1)
                }
            )
        )
        
        (ok true)
    )
)

;; Allocate resources for service funding
(define-public (allocate-resources (recipient principal) (amount uint) (purpose (string-ascii 200)))
    (let
        (
            (allocation-id (var-get next-allocation-id))
        )
        (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_UNAUTHORIZED)
        (asserts! (<= amount (var-get service-fund-balance)) ERR_INSUFFICIENT_FUNDS)
        
        (map-set resource-allocations
            { allocation-id: allocation-id }
            {
                recipient: recipient,
                amount: amount,
                purpose: purpose,
                allocation-date: stacks-block-height,
                status: "pending",
                approved-by: (some tx-sender)
            }
        )
        
        (var-set service-fund-balance (- (var-get service-fund-balance) amount))
        (var-set next-allocation-id (+ allocation-id u1))
        (ok allocation-id)
    )
)

;; Add funds to service pool
(define-public (add-service-funds (amount uint))
    (begin
        (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_UNAUTHORIZED)
        (var-set service-fund-balance (+ (var-get service-fund-balance) amount))
        (ok (var-get service-fund-balance))
    )
)

;; Toggle service availability
(define-public (toggle-service-availability (service-id uint))
    (let
        (
            (service-info (unwrap! (map-get? support-services { service-id: service-id }) ERR_SERVICE_NOT_FOUND))
        )
        (asserts! (is-eq tx-sender (get provider service-info)) ERR_UNAUTHORIZED)
        
        (map-set support-services
            { service-id: service-id }
            (merge service-info { is-available: (not (get is-available service-info)) })
        )
        (ok (not (get is-available service-info)))
    )
)

