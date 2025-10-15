;; ChargeX Payment Processor Contract
;; Handles payment processing, user balances, and transaction management
;; No cross-contract calls, no traits

;; Admin and global configuration
(define-data-var admin principal tx-sender)
(define-data-var total-processed-payments uint u0)
(define-data-var minimum-balance uint u1000000) ;; 1 STX minimum balance
(define-data-var payment-counter uint u0)
(define-data-var total-fees-collected uint u0)

;; User account balances
(define-map user-balances principal uint)

;; Payment transaction history
(define-map payment-history uint {
  user: principal,
  amount: uint,
  payment-type: (string-ascii 20), ;; "deposit", "withdrawal", "charge", "refund"
  timestamp: uint,
  session-id: (optional uint),
  status: (string-ascii 20)
})

;; Pending payments (escrow)
(define-map pending-payments uint {
  user: principal,
  amount: uint,
  recipient: principal,
  session-id: uint,
  created-at: uint,
  expires-at: uint,
  is-released: bool
})

;; User registered status
(define-map registered-users principal bool)

;; Station operator earnings
(define-map operator-earnings principal uint)

;; Constants and errors
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-INSUFFICIENT-BALANCE (err u201))
(define-constant ERR-USER-NOT-REGISTERED (err u202))
(define-constant ERR-USER-ALREADY-REGISTERED (err u203))
(define-constant ERR-INVALID-AMOUNT (err u204))
(define-constant ERR-PAYMENT-NOT-FOUND (err u205))
(define-constant ERR-PAYMENT-EXPIRED (err u206))
(define-constant ERR-PAYMENT-ALREADY-RELEASED (err u207))
(define-constant ERR-MINIMUM-BALANCE-NOT-MET (err u208))
(define-constant ERR-TRANSFER-FAILED (err u209))

;; Helper functions
(define-private (only-admin)
  (if (is-eq tx-sender (var-get admin)) (ok true) ERR-NOT-AUTHORIZED))

(define-private (get-current-time)
  (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))

;; Read-only functions
(define-read-only (get-admin)
  (ok (var-get admin)))

(define-read-only (get-total-payments)
  (ok (var-get total-processed-payments)))

(define-read-only (get-minimum-balance)
  (ok (var-get minimum-balance)))

(define-read-only (get-user-balance (who principal))
  (ok (default-to u0 (map-get? user-balances who))))

(define-read-only (is-user-registered (who principal))
  (ok (default-to false (map-get? registered-users who))))

(define-read-only (get-payment-details (payment-id uint))
  (ok (map-get? payment-history payment-id)))

(define-read-only (get-pending-payment (payment-id uint))
  (ok (map-get? pending-payments payment-id)))

(define-read-only (get-operator-earnings (operator principal))
  (ok (default-to u0 (map-get? operator-earnings operator))))

(define-read-only (get-total-fees-collected)
  (ok (var-get total-fees-collected)))

(define-read-only (can-afford-charge (who principal) (amount uint))
  (let ((balance (default-to u0 (map-get? user-balances who)))
        (min-balance (var-get minimum-balance)))
    (ok (>= balance (+ amount min-balance)))))

;; Admin functions
(define-public (set-admin (new-admin principal))
  (begin
    (asserts! (is-ok (only-admin)) ERR-NOT-AUTHORIZED)
    (var-set admin new-admin)
    (ok true)))

(define-public (set-minimum-balance (new-minimum uint))
  (begin
    (asserts! (is-ok (only-admin)) ERR-NOT-AUTHORIZED)
    (var-set minimum-balance new-minimum)
    (ok new-minimum)))

(define-public (withdraw-fees (amount uint))
  (begin
    (asserts! (is-ok (only-admin)) ERR-NOT-AUTHORIZED)
    (asserts! (<= amount (var-get total-fees-collected)) ERR-INSUFFICIENT-BALANCE)
    (let ((transfer-result (as-contract (stx-transfer? amount (as-contract tx-sender) tx-sender))))
      (match transfer-result
        success (begin
                  (var-set total-fees-collected (- (var-get total-fees-collected) amount))
                  (ok amount))
        err-val (err err-val)))))

;; User registration and account management
(define-public (register-user)
  (begin
    (asserts! (not (default-to false (map-get? registered-users tx-sender))) ERR-USER-ALREADY-REGISTERED)
    (map-set registered-users tx-sender true)
    (map-set user-balances tx-sender u0)
    (print { event: "user-registered", user: tx-sender })
    (ok true)))

(define-public (deposit (amount uint))
  (let ((payment-id (+ (var-get payment-counter) u1))
        (current-time (get-current-time)))
    (begin
      (asserts! (default-to false (map-get? registered-users tx-sender)) ERR-USER-NOT-REGISTERED)
      (asserts! (> amount u0) ERR-INVALID-AMOUNT)
      (let ((transfer-result (stx-transfer? amount tx-sender (as-contract tx-sender))))
        (match transfer-result
          success (begin
                    (let ((current-balance (default-to u0 (map-get? user-balances tx-sender))))
                      (map-set user-balances tx-sender (+ current-balance amount))
                      (map-set payment-history payment-id {
                        user: tx-sender,
                        amount: amount,
                        payment-type: "deposit",
                        timestamp: current-time,
                        session-id: none,
                        status: "completed"
                      })
                      (var-set payment-counter payment-id)
                      (var-set total-processed-payments (+ (var-get total-processed-payments) u1))
                      (print { event: "deposit", user: tx-sender, amount: amount })
                      (ok payment-id)))
          err-val (err err-val))))))

(define-public (withdraw (amount uint))
  (let ((payment-id (+ (var-get payment-counter) u1))
        (current-time (get-current-time))
        (current-balance (default-to u0 (map-get? user-balances tx-sender)))
        (min-balance (var-get minimum-balance)))
    (begin
      (asserts! (default-to false (map-get? registered-users tx-sender)) ERR-USER-NOT-REGISTERED)
      (asserts! (> amount u0) ERR-INVALID-AMOUNT)
      (asserts! (>= current-balance (+ amount min-balance)) ERR-INSUFFICIENT-BALANCE)
      (let ((transfer-result (as-contract (stx-transfer? amount (as-contract tx-sender) tx-sender))))
        (match transfer-result
          success (begin
                    (map-set user-balances tx-sender (- current-balance amount))
                    (map-set payment-history payment-id {
                      user: tx-sender,
                      amount: amount,
                      payment-type: "withdrawal",
                      timestamp: current-time,
                      session-id: none,
                      status: "completed"
                    })
                    (var-set payment-counter payment-id)
                    (var-set total-processed-payments (+ (var-get total-processed-payments) u1))
                    (print { event: "withdrawal", user: tx-sender, amount: amount })
                    (ok payment-id))
          err-val (err err-val))))))

;; Payment processing functions
(define-public (process-charging-payment (session-id uint) (amount uint) (operator principal) (fee-amount uint))
  (let ((payment-id (+ (var-get payment-counter) u1))
        (current-time (get-current-time))
        (current-balance (default-to u0 (map-get? user-balances tx-sender)))
        (min-balance (var-get minimum-balance)))
    (begin
      (asserts! (default-to false (map-get? registered-users tx-sender)) ERR-USER-NOT-REGISTERED)
      (asserts! (> amount u0) ERR-INVALID-AMOUNT)
      (asserts! (>= current-balance (+ amount min-balance)) ERR-INSUFFICIENT-BALANCE)
      (let ((operator-payment (- amount fee-amount)))
        (begin
          ;; Deduct from user balance
          (map-set user-balances tx-sender (- current-balance amount))
          ;; Add to operator earnings
          (let ((current-operator-earnings (default-to u0 (map-get? operator-earnings operator))))
            (map-set operator-earnings operator (+ current-operator-earnings operator-payment)))
          ;; Add fees to collected fees
          (var-set total-fees-collected (+ (var-get total-fees-collected) fee-amount))
          ;; Record payment
          (map-set payment-history payment-id {
            user: tx-sender,
            amount: amount,
            payment-type: "charge",
            timestamp: current-time,
            session-id: (some session-id),
            status: "completed"
          })
          (var-set payment-counter payment-id)
          (var-set total-processed-payments (+ (var-get total-processed-payments) u1))
          (print { 
            event: "charging-payment", 
            user: tx-sender, 
            session-id: session-id, 
            amount: amount,
            operator: operator,
            fee: fee-amount 
          })
          (ok payment-id))))))

(define-public (operator-withdraw-earnings (amount uint))
  (let ((current-earnings (default-to u0 (map-get? operator-earnings tx-sender))))
    (begin
      (asserts! (> amount u0) ERR-INVALID-AMOUNT)
      (asserts! (<= amount current-earnings) ERR-INSUFFICIENT-BALANCE)
      (let ((transfer-result (as-contract (stx-transfer? amount (as-contract tx-sender) tx-sender))))
        (match transfer-result
          success (begin
                    (map-set operator-earnings tx-sender (- current-earnings amount))
                    (print { event: "operator-withdrawal", operator: tx-sender, amount: amount })
                    (ok amount))
          err-val (err err-val))))))

(define-public (create-escrow-payment (recipient principal) (amount uint) (session-id uint) (duration-blocks uint))
  (let ((payment-id (+ (var-get payment-counter) u1))
        (current-time (get-current-time))
        (current-balance (default-to u0 (map-get? user-balances tx-sender)))
        (expires-at (+ current-time (* duration-blocks u600)))) ;; Assuming ~10min per block
    (begin
      (asserts! (default-to false (map-get? registered-users tx-sender)) ERR-USER-NOT-REGISTERED)
      (asserts! (> amount u0) ERR-INVALID-AMOUNT)
      (asserts! (>= current-balance amount) ERR-INSUFFICIENT-BALANCE)
      (map-set user-balances tx-sender (- current-balance amount))
      (map-set pending-payments payment-id {
        user: tx-sender,
        amount: amount,
        recipient: recipient,
        session-id: session-id,
        created-at: current-time,
        expires-at: expires-at,
        is-released: false
      })
      (var-set payment-counter payment-id)
      (print { event: "escrow-created", payment-id: payment-id, user: tx-sender, recipient: recipient, amount: amount })
      (ok payment-id))))

(define-public (release-escrow-payment (payment-id uint))
  (match (map-get? pending-payments payment-id)
    payment-data
      (let ((current-time (get-current-time)))
        (begin
          (asserts! (is-eq tx-sender (get user payment-data)) ERR-NOT-AUTHORIZED)
          (asserts! (not (get is-released payment-data)) ERR-PAYMENT-ALREADY-RELEASED)
          (asserts! (< current-time (get expires-at payment-data)) ERR-PAYMENT-EXPIRED)
          (let ((recipient-earnings (default-to u0 (map-get? operator-earnings (get recipient payment-data)))))
            (map-set operator-earnings (get recipient payment-data) (+ recipient-earnings (get amount payment-data)))
            (map-set pending-payments payment-id (merge payment-data { is-released: true }))
            (print { event: "escrow-released", payment-id: payment-id, recipient: (get recipient payment-data), amount: (get amount payment-data) })
            (ok true))))
    ERR-PAYMENT-NOT-FOUND))
