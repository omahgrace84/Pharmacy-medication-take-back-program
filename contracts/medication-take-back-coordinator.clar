;; Pharmacy Medication Take-Back Program Contract
;; Coordinates collection events, manages disposal kiosks, and tracks pharmaceutical waste disposal

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-insufficient-capacity (err u105))
(define-constant err-event-closed (err u106))

;; Data Variables
(define-data-var location-id-nonce uint u0)
(define-data-var event-id-nonce uint u0)
(define-data-var kiosk-id-nonce uint u0)
(define-data-var disposal-id-nonce uint u0)

;; Data Maps
(define-map collection-locations
    { location-id: uint }
    {
        owner: principal,
        location-type: (string-ascii 50),
        address: (string-ascii 200),
        dea-authorized: bool,
        active: bool,
        total-collected: uint
    }
)

(define-map collection-events
    { event-id: uint }
    {
        location-id: uint,
        coordinator: principal,
        event-date: uint,
        end-date: uint,
        status: (string-ascii 20),
        volume-collected: uint,
        participant-count: uint,
        event-type: (string-ascii 50)
    }
)

(define-map disposal-kiosks
    { kiosk-id: uint }
    {
        location-id: uint,
        installation-date: uint,
        kiosk-capacity: uint,
        current-volume: uint,
        last-serviced: uint,
        operational: bool,
        dea-registered: bool
    }
)

(define-map disposal-records
    { disposal-id: uint }
    {
        event-id: uint,
        kiosk-id: uint,
        disposal-date: uint,
        weight-collected: uint,
        medication-types: (string-ascii 200),
        disposed-by: principal,
        dea-compliant: bool,
        disposal-method: (string-ascii 100)
    }
)

(define-map public-health-stats
    { period: uint }
    {
        total-events: uint,
        total-volume: uint,
        total-participants: uint,
        overdose-prevention-estimate: uint
    }
)

(define-map authorized-coordinators principal bool)
(define-map authorized-collectors principal bool)

;; Private Functions
(define-private (is-owner)
    (is-eq tx-sender contract-owner)
)

(define-private (is-authorized-coordinator)
    (default-to false (map-get? authorized-coordinators tx-sender))
)

(define-private (is-authorized-collector)
    (default-to false (map-get? authorized-collectors tx-sender))
)

(define-private (calculate-capacity-remaining (capacity uint) (current uint))
    (if (>= current capacity)
        u0
        (- capacity current)
    )
)

;; Public Functions - Location Management
(define-public (register-location 
    (location-type (string-ascii 50))
    (address (string-ascii 200))
    (dea-authorized bool))
    (let
        (
            (location-id (+ (var-get location-id-nonce) u1))
        )
        (asserts! (or (is-owner) (is-authorized-coordinator)) err-unauthorized)
        (map-set collection-locations
            { location-id: location-id }
            {
                owner: tx-sender,
                location-type: location-type,
                address: address,
                dea-authorized: dea-authorized,
                active: true,
                total-collected: u0
            }
        )
        (var-set location-id-nonce location-id)
        (ok location-id)
    )
)

(define-public (update-location-status (location-id uint) (active bool))
    (let
        (
            (location (unwrap! (map-get? collection-locations { location-id: location-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender (get owner location)) err-unauthorized)
        (map-set collection-locations
            { location-id: location-id }
            (merge location { active: active })
        )
        (ok true)
    )
)

;; Public Functions - Authorization Management
(define-public (authorize-coordinator (coordinator principal))
    (begin
        (asserts! (is-owner) err-owner-only)
        (ok (map-set authorized-coordinators coordinator true))
    )
)

(define-public (revoke-coordinator (coordinator principal))
    (begin
        (asserts! (is-owner) err-owner-only)
        (ok (map-delete authorized-coordinators coordinator))
    )
)

(define-public (authorize-collector (collector principal))
    (begin
        (asserts! (is-owner) err-owner-only)
        (ok (map-set authorized-collectors collector true))
    )
)

(define-public (revoke-collector (collector principal))
    (begin
        (asserts! (is-owner) err-owner-only)
        (ok (map-delete authorized-collectors collector))
    )
)

;; Public Functions - Event Management
(define-public (schedule-event
    (location-id uint)
    (event-date uint)
    (end-date uint)
    (event-type (string-ascii 50)))
    (let
        (
            (event-id (+ (var-get event-id-nonce) u1))
            (location (unwrap! (map-get? collection-locations { location-id: location-id }) err-not-found))
        )
        (asserts! (is-authorized-coordinator) err-unauthorized)
        (asserts! (get active location) err-invalid-status)
        (map-set collection-events
            { event-id: event-id }
            {
                location-id: location-id,
                coordinator: tx-sender,
                event-date: event-date,
                end-date: end-date,
                status: "scheduled",
                volume-collected: u0,
                participant-count: u0,
                event-type: event-type
            }
        )
        (var-set event-id-nonce event-id)
        (ok event-id)
    )
)

(define-public (record-event-collection
    (event-id uint)
    (volume uint)
    (participants uint))
    (let
        (
            (event (unwrap! (map-get? collection-events { event-id: event-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender (get coordinator event)) err-unauthorized)
        (map-set collection-events
            { event-id: event-id }
            (merge event {
                volume-collected: (+ (get volume-collected event) volume),
                participant-count: (+ (get participant-count event) participants)
            })
        )
        (let
            (
                (location (unwrap! (map-get? collection-locations { location-id: (get location-id event) }) err-not-found))
            )
            (map-set collection-locations
                { location-id: (get location-id event) }
                (merge location {
                    total-collected: (+ (get total-collected location) volume)
                })
            )
        )
        (ok true)
    )
)

(define-public (close-event (event-id uint))
    (let
        (
            (event (unwrap! (map-get? collection-events { event-id: event-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender (get coordinator event)) err-unauthorized)
        (map-set collection-events
            { event-id: event-id }
            (merge event { status: "completed" })
        )
        (ok true)
    )
)

;; Public Functions - Kiosk Management
(define-public (install-kiosk
    (location-id uint)
    (capacity uint)
    (dea-registered bool))
    (let
        (
            (kiosk-id (+ (var-get kiosk-id-nonce) u1))
            (location (unwrap! (map-get? collection-locations { location-id: location-id }) err-not-found))
        )
        (asserts! (is-authorized-coordinator) err-unauthorized)
        (asserts! (get active location) err-invalid-status)
        (map-set disposal-kiosks
            { kiosk-id: kiosk-id }
            {
                location-id: location-id,
                installation-date: block-height,
                kiosk-capacity: capacity,
                current-volume: u0,
                last-serviced: block-height,
                operational: true,
                dea-registered: dea-registered
            }
        )
        (var-set kiosk-id-nonce kiosk-id)
        (ok kiosk-id)
    )
)

(define-public (service-kiosk (kiosk-id uint) (volume-removed uint))
    (let
        (
            (kiosk (unwrap! (map-get? disposal-kiosks { kiosk-id: kiosk-id }) err-not-found))
        )
        (asserts! (is-authorized-collector) err-unauthorized)
        (map-set disposal-kiosks
            { kiosk-id: kiosk-id }
            (merge kiosk {
                current-volume: u0,
                last-serviced: block-height
            })
        )
        (let
            (
                (location (unwrap! (map-get? collection-locations { location-id: (get location-id kiosk) }) err-not-found))
            )
            (map-set collection-locations
                { location-id: (get location-id kiosk) }
                (merge location {
                    total-collected: (+ (get total-collected location) volume-removed)
                })
            )
        )
        (ok true)
    )
)

(define-public (add-to-kiosk (kiosk-id uint) (weight uint))
    (let
        (
            (kiosk (unwrap! (map-get? disposal-kiosks { kiosk-id: kiosk-id }) err-not-found))
            (new-volume (+ (get current-volume kiosk) weight))
        )
        (asserts! (get operational kiosk) err-invalid-status)
        (asserts! (<= new-volume (get kiosk-capacity kiosk)) err-insufficient-capacity)
        (map-set disposal-kiosks
            { kiosk-id: kiosk-id }
            (merge kiosk { current-volume: new-volume })
        )
        (ok true)
    )
)

;; Public Functions - Disposal Documentation
(define-public (record-disposal
    (event-id uint)
    (kiosk-id uint)
    (weight uint)
    (medication-types (string-ascii 200))
    (disposal-method (string-ascii 100))
    (dea-compliant bool))
    (let
        (
            (disposal-id (+ (var-get disposal-id-nonce) u1))
        )
        (asserts! (is-authorized-collector) err-unauthorized)
        (map-set disposal-records
            { disposal-id: disposal-id }
            {
                event-id: event-id,
                kiosk-id: kiosk-id,
                disposal-date: block-height,
                weight-collected: weight,
                medication-types: medication-types,
                disposed-by: tx-sender,
                dea-compliant: dea-compliant,
                disposal-method: disposal-method
            }
        )
        (var-set disposal-id-nonce disposal-id)
        (ok disposal-id)
    )
)

;; Public Functions - Public Health Tracking
(define-public (update-public-health-stats
    (period uint)
    (events uint)
    (volume uint)
    (participants uint)
    (prevention-estimate uint))
    (begin
        (asserts! (is-owner) err-owner-only)
        (ok (map-set public-health-stats
            { period: period }
            {
                total-events: events,
                total-volume: volume,
                total-participants: participants,
                overdose-prevention-estimate: prevention-estimate
            }
        ))
    )
)

;; Read-Only Functions
(define-read-only (get-location (location-id uint))
    (ok (map-get? collection-locations { location-id: location-id }))
)

(define-read-only (get-event (event-id uint))
    (ok (map-get? collection-events { event-id: event-id }))
)

(define-read-only (get-kiosk (kiosk-id uint))
    (ok (map-get? disposal-kiosks { kiosk-id: kiosk-id }))
)

(define-read-only (get-disposal-record (disposal-id uint))
    (ok (map-get? disposal-records { disposal-id: disposal-id }))
)

(define-read-only (get-public-health-stats (period uint))
    (ok (map-get? public-health-stats { period: period }))
)

(define-read-only (get-kiosk-capacity-remaining (kiosk-id uint))
    (match (map-get? disposal-kiosks { kiosk-id: kiosk-id })
        kiosk (ok (calculate-capacity-remaining (get kiosk-capacity kiosk) (get current-volume kiosk)))
        (err err-not-found)
    )
)

(define-read-only (is-coordinator-authorized (coordinator principal))
    (ok (default-to false (map-get? authorized-coordinators coordinator)))
)

(define-read-only (is-collector-authorized (collector principal))
    (ok (default-to false (map-get? authorized-collectors collector)))
)

