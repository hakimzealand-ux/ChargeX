;; ChargeX Charging Station Contract
;; Manages EV charging stations, sessions, and transparent pricing
;; No cross-contract calls, no traits

;; Admin and global configuration
(define-data-var admin principal tx-sender)
(define-data-var total-stations uint u0)
(define-data-var base-rate-per-kwh uint u100000) ;; 0.1 STX per kWh in microstacks
(define-data-var network-fee-percentage uint u5) ;; 5% network fee
(define-data-var session-counter uint u0)

;; Station information
(define-map stations uint {
  operator: principal,
  location: (string-ascii 100),
  rate-per-kwh: uint,
  is-active: bool,
  total-energy-sold: uint,
  total-sessions: uint
})

;; Charging sessions
(define-map sessions uint {
  station-id: uint,
  user: principal,
  start-time: uint,
  end-time: (optional uint),
  energy-consumed: uint, ;; in Wh (watt-hours)
  total-cost: uint,
  is-completed: bool,
  payment-status: (string-ascii 20)
})

;; Station operator assignments
(define-map station-operators principal bool)

;; User session tracking
(define-map user-active-sessions principal (optional uint))

;; Constants and errors
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-STATION-NOT-FOUND (err u101))
(define-constant ERR-STATION-INACTIVE (err u102))
(define-constant ERR-SESSION-NOT-FOUND (err u103))
(define-constant ERR-SESSION-ALREADY-COMPLETED (err u104))
(define-constant ERR-ACTIVE-SESSION-EXISTS (err u105))
(define-constant ERR-NOT-SESSION-OWNER (err u106))
(define-constant ERR-INVALID-ENERGY-AMOUNT (err u107))
(define-constant ERR-INVALID-RATE (err u108))

;; Helper functions
(define-private (only-admin)
  (if (is-eq tx-sender (var-get admin)) (ok true) ERR-NOT-AUTHORIZED))

(define-private (only-station-operator)
  (if (default-to false (map-get? station-operators tx-sender)) 
      (ok true) 
      ERR-NOT-AUTHORIZED))

;; Read-only functions
(define-read-only (get-admin)
  (ok (var-get admin)))

(define-read-only (get-total-stations)
  (ok (var-get total-stations)))

(define-read-only (get-base-rate)
  (ok (var-get base-rate-per-kwh)))

(define-read-only (get-network-fee)
  (ok (var-get network-fee-percentage)))

(define-read-only (get-station (station-id uint))
  (ok (map-get? stations station-id)))

(define-read-only (get-session (session-id uint))
  (ok (map-get? sessions session-id)))

(define-read-only (is-station-operator (who principal))
  (ok (default-to false (map-get? station-operators who))))

(define-read-only (get-user-active-session (who principal))
  (ok (map-get? user-active-sessions who)))

(define-read-only (calculate-charging-cost (energy-wh uint) (rate-per-kwh uint))
  (let ((energy-kwh (/ energy-wh u1000)) ;; Convert Wh to kWh
        (base-cost (* energy-kwh rate-per-kwh))
        (network-fee (/ (* base-cost (var-get network-fee-percentage)) u100)))
    (ok (+ base-cost network-fee))))

(define-read-only (get-session-cost-estimate (session-id uint) (estimated-energy-wh uint))
  (match (map-get? sessions session-id)
    session-data
      (match (map-get? stations (get station-id session-data))
        station-data
          (calculate-charging-cost estimated-energy-wh (get rate-per-kwh station-data))
        ERR-STATION-NOT-FOUND)
    ERR-SESSION-NOT-FOUND))

;; Admin functions
(define-public (set-admin (new-admin principal))
  (begin
    (asserts! (is-ok (only-admin)) ERR-NOT-AUTHORIZED)
    (var-set admin new-admin)
    (ok true)))

(define-public (set-base-rate (new-rate uint))
  (begin
    (asserts! (is-ok (only-admin)) ERR-NOT-AUTHORIZED)
    (asserts! (> new-rate u0) ERR-INVALID-RATE)
    (var-set base-rate-per-kwh new-rate)
    (ok new-rate)))

(define-public (set-network-fee (new-fee uint))
  (begin
    (asserts! (is-ok (only-admin)) ERR-NOT-AUTHORIZED)
    (asserts! (<= new-fee u100) (err u109)) ;; Max 100% fee
    (var-set network-fee-percentage new-fee)
    (ok new-fee)))

(define-public (add-station-operator (operator principal))
  (begin
    (asserts! (is-ok (only-admin)) ERR-NOT-AUTHORIZED)
    (map-set station-operators operator true)
    (ok true)))

(define-public (remove-station-operator (operator principal))
  (begin
    (asserts! (is-ok (only-admin)) ERR-NOT-AUTHORIZED)
    (map-delete station-operators operator)
    (ok true)))

;; Station management functions
(define-public (register-station (location (string-ascii 100)) (rate-per-kwh uint))
  (let ((station-id (+ (var-get total-stations) u1)))
    (begin
      (asserts! (is-ok (only-station-operator)) ERR-NOT-AUTHORIZED)
      (asserts! (> rate-per-kwh u0) ERR-INVALID-RATE)
      (map-set stations station-id {
        operator: tx-sender,
        location: location,
        rate-per-kwh: rate-per-kwh,
        is-active: true,
        total-energy-sold: u0,
        total-sessions: u0
      })
      (var-set total-stations station-id)
      (print { event: "station-registered", station-id: station-id, operator: tx-sender, location: location })
      (ok station-id))))

(define-public (update-station-rate (station-id uint) (new-rate uint))
  (match (map-get? stations station-id)
    station-data
      (begin
        (asserts! (is-eq tx-sender (get operator station-data)) ERR-NOT-AUTHORIZED)
        (asserts! (> new-rate u0) ERR-INVALID-RATE)
        (map-set stations station-id (merge station-data { rate-per-kwh: new-rate }))
        (ok new-rate))
    ERR-STATION-NOT-FOUND))

(define-public (toggle-station-status (station-id uint))
  (match (map-get? stations station-id)
    station-data
      (begin
        (asserts! (is-eq tx-sender (get operator station-data)) ERR-NOT-AUTHORIZED)
        (let ((new-status (not (get is-active station-data))))
          (map-set stations station-id (merge station-data { is-active: new-status }))
          (ok new-status)))
    ERR-STATION-NOT-FOUND))

;; Session management functions
(define-public (start-charging-session (station-id uint))
  (let ((session-id (+ (var-get session-counter) u1))
        (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1)))))
    (match (map-get? stations station-id)
      station-data
        (begin
          (asserts! (get is-active station-data) ERR-STATION-INACTIVE)
          (asserts! (is-none (map-get? user-active-sessions tx-sender)) ERR-ACTIVE-SESSION-EXISTS)
          (map-set sessions session-id {
            station-id: station-id,
            user: tx-sender,
            start-time: current-time,
            end-time: none,
            energy-consumed: u0,
            total-cost: u0,
            is-completed: false,
            payment-status: "pending"
          })
          (map-set user-active-sessions tx-sender (some session-id))
          (var-set session-counter session-id)
          (print { event: "session-started", session-id: session-id, station-id: station-id, user: tx-sender })
          (ok session-id))
      ERR-STATION-NOT-FOUND)))

(define-public (end-charging-session (session-id uint) (energy-consumed-wh uint))
  (let ((current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1)))))
    (match (map-get? sessions session-id)
      session-data
        (begin
          (asserts! (is-eq tx-sender (get user session-data)) ERR-NOT-SESSION-OWNER)
          (asserts! (not (get is-completed session-data)) ERR-SESSION-ALREADY-COMPLETED)
          (asserts! (> energy-consumed-wh u0) ERR-INVALID-ENERGY-AMOUNT)
          (match (map-get? stations (get station-id session-data))
            station-data
              (let ((total-cost (unwrap-panic (calculate-charging-cost energy-consumed-wh (get rate-per-kwh station-data)))))
                (begin
                  (map-set sessions session-id (merge session-data {
                    end-time: (some current-time),
                    energy-consumed: energy-consumed-wh,
                    total-cost: total-cost,
                    is-completed: true,
                    payment-status: "completed"
                  }))
                  (map-set stations (get station-id session-data) (merge station-data {
                    total-energy-sold: (+ (get total-energy-sold station-data) energy-consumed-wh),
                    total-sessions: (+ (get total-sessions station-data) u1)
                  }))
                  (map-delete user-active-sessions tx-sender)
                  (print { 
                    event: "session-completed", 
                    session-id: session-id, 
                    energy-consumed: energy-consumed-wh, 
                    total-cost: total-cost 
                  })
                  (ok { session-id: session-id, total-cost: total-cost })))
            ERR-STATION-NOT-FOUND))
      ERR-SESSION-NOT-FOUND)))
