;; sidewalk-repair-manager
;; Process repair requests, schedule inspections, coordinate contractor bids,
;; track repair completion, and ensure ADA compliance

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-data (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-bid-closed (err u105))
(define-constant err-not-lowest-bid (err u106))

;; Priority levels
(define-constant priority-low u1)
(define-constant priority-medium u2)
(define-constant priority-high u3)
(define-constant priority-emergency u4)

;; Request status
(define-constant status-submitted u0)
(define-constant status-inspection-scheduled u1)
(define-constant status-inspection-complete u2)
(define-constant status-bidding-open u3)
(define-constant status-contractor-selected u4)
(define-constant status-repair-in-progress u5)
(define-constant status-repair-complete u6)
(define-constant status-verified u7)
(define-constant status-closed u8)

;; Severity levels
(define-constant severity-minor u1)
(define-constant severity-moderate u2)
(define-constant severity-major u3)
(define-constant severity-hazardous u4)

;; Data Variables
(define-data-var repair-request-counter uint u0)
(define-data-var inspection-counter uint u0)
(define-data-var bid-counter uint u0)
(define-data-var repair-work-counter uint u0)

;; Data Maps
(define-map repair-requests
    uint
    {
        resident-address: principal,
        location: (string-ascii 200),
        description: (string-ascii 500),
        photo-hash: (buff 32),
        submission-date: uint,
        priority: uint,
        status: uint,
        estimated-cost: (optional uint),
        assigned-inspector: (optional principal),
        selected-contractor: (optional principal)
    }
)

(define-map inspections
    uint
    {
        request-id: uint,
        inspector: principal,
        scheduled-date: uint,
        inspection-date: (optional uint),
        severity-level: (optional uint),
        ada-compliance-issue: (optional bool),
        length-affected: (optional uint),
        width-affected: (optional uint),
        depth-damage: (optional uint),
        repair-notes: (optional (string-ascii 500)),
        estimated-repair-cost: (optional uint),
        photos-hash: (optional (buff 32))
    }
)

(define-map contractor-bids
    uint
    {
        request-id: uint,
        contractor: principal,
        bid-amount: uint,
        estimated-days: uint,
        bid-date: uint,
        materials-description: (string-ascii 300),
        ada-certification: bool,
        insurance-verified: bool,
        selected: bool
    }
)

(define-map repair-work
    uint
    {
        request-id: uint,
        bid-id: uint,
        contractor: principal,
        start-date: uint,
        completion-date: (optional uint),
        actual-cost: (optional uint),
        ada-compliant: (optional bool),
        warranty-period: uint,
        work-notes: (optional (string-ascii 500)),
        verified-by: (optional principal),
        verification-date: (optional uint)
    }
)

(define-map authorized-inspectors
    principal
    {
        name: (string-ascii 100),
        badge-number: (string-ascii 50),
        certified-ada: bool,
        active: bool,
        inspections-completed: uint
    }
)

(define-map registered-contractors
    principal
    {
        company-name: (string-ascii 100),
        license-number: (string-ascii 50),
        ada-certified: bool,
        insurance-current: bool,
        active: bool,
        jobs-completed: uint,
        total-bids-won: uint
    }
)

(define-map request-bids
    { request-id: uint, contractor: principal }
    uint
)

(define-map ada-compliance-records
    uint
    {
        request-id: uint,
        compliant: bool,
        slope-measurement: uint,
        width-measurement: uint,
        surface-quality: (string-ascii 100),
        inspector: principal,
        verification-date: uint,
        notes: (string-ascii 300)
    }
)

(define-map payment-records
    uint
    {
        request-id: uint,
        contractor: principal,
        amount-paid: uint,
        payment-date: uint,
        authorized-by: principal,
        payment-method: (string-ascii 50)
    }
)

;; Authorization Functions
(define-private (is-contract-owner)
    (is-eq tx-sender contract-owner)
)

(define-private (is-authorized-inspector)
    (match (map-get? authorized-inspectors tx-sender)
        inspector (get active inspector)
        false
    )
)

(define-private (is-registered-contractor)
    (match (map-get? registered-contractors tx-sender)
        contractor (and (get active contractor) (get insurance-current contractor))
        false
    )
)

;; Public Functions

;; Register inspector
(define-public (register-inspector (inspector-address principal)
                                  (name (string-ascii 100))
                                  (badge-number (string-ascii 50))
                                  (certified-ada bool))
    (begin
        (asserts! (is-contract-owner) err-owner-only)
        (map-set authorized-inspectors inspector-address
            {
                name: name,
                badge-number: badge-number,
                certified-ada: certified-ada,
                active: true,
                inspections-completed: u0
            }
        )
        (ok true)
    )
)

;; Register contractor
(define-public (register-contractor (contractor-address principal)
                                   (company-name (string-ascii 100))
                                   (license-number (string-ascii 50))
                                   (ada-certified bool)
                                   (insurance-current bool))
    (begin
        (asserts! (is-contract-owner) err-owner-only)
        (map-set registered-contractors contractor-address
            {
                company-name: company-name,
                license-number: license-number,
                ada-certified: ada-certified,
                insurance-current: insurance-current,
                active: true,
                jobs-completed: u0,
                total-bids-won: u0
            }
        )
        (ok true)
    )
)

;; Submit repair request
(define-public (submit-repair-request (location (string-ascii 200))
                                     (description (string-ascii 500))
                                     (photo-hash (buff 32))
                                     (priority uint))
    (let
        (
            (request-id (+ (var-get repair-request-counter) u1))
        )
        (asserts! (<= priority priority-emergency) err-invalid-data)
        (asserts! (> (len location) u0) err-invalid-data)
        (map-set repair-requests request-id
            {
                resident-address: tx-sender,
                location: location,
                description: description,
                photo-hash: photo-hash,
                submission-date: stacks-block-height,
                priority: priority,
                status: status-submitted,
                estimated-cost: none,
                assigned-inspector: none,
                selected-contractor: none
            }
        )
        (var-set repair-request-counter request-id)
        (ok request-id)
    )
)

;; Schedule inspection
(define-public (schedule-inspection (request-id uint) (scheduled-date uint))
    (let
        (
            (request (unwrap! (map-get? repair-requests request-id) err-not-found))
            (inspection-id (+ (var-get inspection-counter) u1))
        )
        (asserts! (is-authorized-inspector) err-unauthorized)
        (asserts! (is-eq (get status request) status-submitted) err-invalid-status)
        (map-set inspections inspection-id
            {
                request-id: request-id,
                inspector: tx-sender,
                scheduled-date: scheduled-date,
                inspection-date: none,
                severity-level: none,
                ada-compliance-issue: none,
                length-affected: none,
                width-affected: none,
                depth-damage: none,
                repair-notes: none,
                estimated-repair-cost: none,
                photos-hash: none
            }
        )
        (map-set repair-requests request-id
            (merge request {
                status: status-inspection-scheduled,
                assigned-inspector: (some tx-sender)
            })
        )
        (var-set inspection-counter inspection-id)
        (ok inspection-id)
    )
)

;; Complete inspection
(define-public (complete-inspection (inspection-id uint)
                                   (severity-level uint)
                                   (ada-issue bool)
                                   (length uint)
                                   (width uint)
                                   (depth uint)
                                   (repair-notes (string-ascii 500))
                                   (estimated-cost uint)
                                   (photos-hash (buff 32)))
    (let
        (
            (inspection (unwrap! (map-get? inspections inspection-id) err-not-found))
            (request-id (get request-id inspection))
            (request (unwrap! (map-get? repair-requests request-id) err-not-found))
        )
        (asserts! (is-authorized-inspector) err-unauthorized)
        (asserts! (<= severity-level severity-hazardous) err-invalid-data)
        (map-set inspections inspection-id
            (merge inspection {
                inspection-date: (some stacks-block-height),
                severity-level: (some severity-level),
                ada-compliance-issue: (some ada-issue),
                length-affected: (some length),
                width-affected: (some width),
                depth-damage: (some depth),
                repair-notes: (some repair-notes),
                estimated-repair-cost: (some estimated-cost),
                photos-hash: (some photos-hash)
            })
        )
        (map-set repair-requests request-id
            (merge request {
                status: status-inspection-complete,
                estimated-cost: (some estimated-cost)
            })
        )
        (let ((inspector (unwrap! (map-get? authorized-inspectors tx-sender) err-not-found)))
            (map-set authorized-inspectors tx-sender
                (merge inspector {
                    inspections-completed: (+ (get inspections-completed inspector) u1)
                })
            )
        )
        (ok true)
    )
)

;; Open bidding
(define-public (open-bidding (request-id uint))
    (let
        (
            (request (unwrap! (map-get? repair-requests request-id) err-not-found))
        )
        (asserts! (is-contract-owner) err-owner-only)
        (asserts! (is-eq (get status request) status-inspection-complete) err-invalid-status)
        (map-set repair-requests request-id
            (merge request { status: status-bidding-open })
        )
        (ok true)
    )
)

;; Submit contractor bid
(define-public (submit-bid (request-id uint)
                          (bid-amount uint)
                          (estimated-days uint)
                          (materials-description (string-ascii 300)))
    (let
        (
            (request (unwrap! (map-get? repair-requests request-id) err-not-found))
            (contractor (unwrap! (map-get? registered-contractors tx-sender) err-not-found))
            (bid-id (+ (var-get bid-counter) u1))
        )
        (asserts! (is-registered-contractor) err-unauthorized)
        (asserts! (is-eq (get status request) status-bidding-open) err-bid-closed)
        (asserts! (> bid-amount u0) err-invalid-data)
        (map-set contractor-bids bid-id
            {
                request-id: request-id,
                contractor: tx-sender,
                bid-amount: bid-amount,
                estimated-days: estimated-days,
                bid-date: stacks-block-height,
                materials-description: materials-description,
                ada-certification: (get ada-certified contractor),
                insurance-verified: (get insurance-current contractor),
                selected: false
            }
        )
        (map-set request-bids { request-id: request-id, contractor: tx-sender } bid-id)
        (var-set bid-counter bid-id)
        (ok bid-id)
    )
)

;; Select contractor
(define-public (select-contractor (request-id uint) (bid-id uint))
    (let
        (
            (request (unwrap! (map-get? repair-requests request-id) err-not-found))
            (bid (unwrap! (map-get? contractor-bids bid-id) err-not-found))
        )
        (asserts! (is-contract-owner) err-owner-only)
        (asserts! (is-eq (get status request) status-bidding-open) err-invalid-status)
        (asserts! (is-eq (get request-id bid) request-id) err-invalid-data)
        (map-set contractor-bids bid-id
            (merge bid { selected: true })
        )
        (map-set repair-requests request-id
            (merge request {
                status: status-contractor-selected,
                selected-contractor: (some (get contractor bid))
            })
        )
        (let ((contractor (unwrap! (map-get? registered-contractors (get contractor bid)) err-not-found)))
            (map-set registered-contractors (get contractor bid)
                (merge contractor {
                    total-bids-won: (+ (get total-bids-won contractor) u1)
                })
            )
        )
        (ok true)
    )
)

;; Start repair work
(define-public (start-repair (request-id uint) (bid-id uint) (warranty-period uint))
    (let
        (
            (request (unwrap! (map-get? repair-requests request-id) err-not-found))
            (bid (unwrap! (map-get? contractor-bids bid-id) err-not-found))
            (work-id (+ (var-get repair-work-counter) u1))
        )
        (asserts! (is-registered-contractor) err-unauthorized)
        (asserts! (is-eq (get selected-contractor request) (some tx-sender)) err-unauthorized)
        (asserts! (get selected bid) err-unauthorized)
        (map-set repair-work work-id
            {
                request-id: request-id,
                bid-id: bid-id,
                contractor: tx-sender,
                start-date: stacks-block-height,
                completion-date: none,
                actual-cost: none,
                ada-compliant: none,
                warranty-period: warranty-period,
                work-notes: none,
                verified-by: none,
                verification-date: none
            }
        )
        (map-set repair-requests request-id
            (merge request { status: status-repair-in-progress })
        )
        (var-set repair-work-counter work-id)
        (ok work-id)
    )
)

;; Complete repair
(define-public (complete-repair (work-id uint)
                               (actual-cost uint)
                               (work-notes (string-ascii 500)))
    (let
        (
            (work (unwrap! (map-get? repair-work work-id) err-not-found))
            (request (unwrap! (map-get? repair-requests (get request-id work)) err-not-found))
        )
        (asserts! (is-registered-contractor) err-unauthorized)
        (asserts! (is-eq (get contractor work) tx-sender) err-unauthorized)
        (map-set repair-work work-id
            (merge work {
                completion-date: (some stacks-block-height),
                actual-cost: (some actual-cost),
                work-notes: (some work-notes)
            })
        )
        (map-set repair-requests (get request-id work)
            (merge request { status: status-repair-complete })
        )
        (ok true)
    )
)

;; Verify repair and ADA compliance
(define-public (verify-repair (work-id uint)
                             (ada-compliant bool)
                             (slope uint)
                             (width uint)
                             (surface-quality (string-ascii 100))
                             (notes (string-ascii 300)))
    (let
        (
            (work (unwrap! (map-get? repair-work work-id) err-not-found))
            (request-id (get request-id work))
            (request (unwrap! (map-get? repair-requests request-id) err-not-found))
        )
        (asserts! (is-authorized-inspector) err-unauthorized)
        (map-set repair-work work-id
            (merge work {
                ada-compliant: (some ada-compliant),
                verified-by: (some tx-sender),
                verification-date: (some stacks-block-height)
            })
        )
        (map-set ada-compliance-records work-id
            {
                request-id: request-id,
                compliant: ada-compliant,
                slope-measurement: slope,
                width-measurement: width,
                surface-quality: surface-quality,
                inspector: tx-sender,
                verification-date: stacks-block-height,
                notes: notes
            }
        )
        (map-set repair-requests request-id
            (merge request { status: status-verified })
        )
        (if ada-compliant
            (let ((contractor (unwrap! (map-get? registered-contractors (get contractor work)) err-not-found)))
                (map-set registered-contractors (get contractor work)
                    (merge contractor {
                        jobs-completed: (+ (get jobs-completed contractor) u1)
                    })
                )
            )
            true
        )
        (ok true)
    )
)

;; Close request
(define-public (close-request (request-id uint))
    (let
        (
            (request (unwrap! (map-get? repair-requests request-id) err-not-found))
        )
        (asserts! (is-contract-owner) err-owner-only)
        (asserts! (is-eq (get status request) status-verified) err-invalid-status)
        (map-set repair-requests request-id
            (merge request { status: status-closed })
        )
        (ok true)
    )
)

;; Read-only Functions

(define-read-only (get-repair-request (request-id uint))
    (ok (map-get? repair-requests request-id))
)

(define-read-only (get-inspection (inspection-id uint))
    (ok (map-get? inspections inspection-id))
)

(define-read-only (get-bid (bid-id uint))
    (ok (map-get? contractor-bids bid-id))
)

(define-read-only (get-repair-work (work-id uint))
    (ok (map-get? repair-work work-id))
)

(define-read-only (get-inspector-info (inspector-address principal))
    (ok (map-get? authorized-inspectors inspector-address))
)

(define-read-only (get-contractor-info (contractor-address principal))
    (ok (map-get? registered-contractors contractor-address))
)

(define-read-only (get-ada-compliance (work-id uint))
    (ok (map-get? ada-compliance-records work-id))
)

(define-read-only (get-request-counter)
    (ok (var-get repair-request-counter))
)

(define-read-only (get-inspection-counter)
    (ok (var-get inspection-counter))
)

(define-read-only (get-bid-counter)
    (ok (var-get bid-counter))
)

(define-read-only (get-repair-work-counter)
    (ok (var-get repair-work-counter))
)

(define-read-only (get-contract-owner)
    (ok contract-owner)
)
