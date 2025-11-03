;; Wrist Rotation to Steps Model
;; Calibrates couch-based cardio equivalence by converting wrist movements into step counts

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-invalid-input (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-unauthorized (err u104))

;; Default calibration factor: 10 rotations = 1 step
(define-constant default-calibration-factor u10)

;; Data Variables
(define-data-var total-users uint u0)
(define-data-var total-rotations uint u0)
(define-data-var total-steps-calculated uint u0)
(define-data-var global-calibration-factor uint default-calibration-factor)

;; Data Maps

;; User profile storing movement data
(define-map user-profiles
  principal
  {
    total-rotations: uint,
    total-steps: uint,
    calibration-factor: uint,
    last-activity-block: uint,
    activity-count: uint,
    is-active: bool
  }
)

;; Activity sessions for detailed tracking
(define-map activity-sessions
  { user: principal, session-id: uint }
  {
    rotations: uint,
    steps-converted: uint,
    timestamp: uint,
    duration: uint,
    calibration-used: uint
  }
)

;; Session counter per user
(define-map user-session-count
  principal
  uint
)

;; Daily statistics
(define-map daily-stats
  { user: principal, day: uint }
  {
    rotations: uint,
    steps: uint,
    sessions: uint
  }
)

;; Calibration history
(define-map calibration-history
  { user: principal, version: uint }
  {
    factor: uint,
    set-at-block: uint,
    reason: (string-ascii 100)
  }
)

(define-map user-calibration-version
  principal
  uint
)

;; Read-only functions

(define-read-only (get-user-profile (user principal))
  (ok (map-get? user-profiles user))
)

(define-read-only (get-activity-session (user principal) (session-id uint))
  (ok (map-get? activity-sessions { user: user, session-id: session-id }))
)

(define-read-only (get-user-session-count (user principal))
  (ok (default-to u0 (map-get? user-session-count user)))
)

(define-read-only (get-daily-stats (user principal) (day uint))
  (ok (map-get? daily-stats { user: user, day: day }))
)

(define-read-only (get-total-users)
  (ok (var-get total-users))
)

(define-read-only (get-total-rotations)
  (ok (var-get total-rotations))
)

(define-read-only (get-total-steps)
  (ok (var-get total-steps-calculated))
)

(define-read-only (get-global-calibration-factor)
  (ok (var-get global-calibration-factor))
)

(define-read-only (calculate-steps-from-rotations (rotations uint) (calibration-factor uint))
  (ok (/ rotations calibration-factor))
)

(define-read-only (get-user-calibration-history (user principal) (version uint))
  (ok (map-get? calibration-history { user: user, version: version }))
)

(define-read-only (get-user-calibration-version (user principal))
  (ok (default-to u0 (map-get? user-calibration-version user)))
)

;; Public functions

;; Register new user
(define-public (register-user)
  (let
    (
      (user tx-sender)
      (existing-profile (map-get? user-profiles user))
    )
    (asserts! (is-none existing-profile) err-already-exists)
    (map-set user-profiles user
      {
        total-rotations: u0,
        total-steps: u0,
        calibration-factor: (var-get global-calibration-factor),
        last-activity-block: stacks-block-height,
        activity-count: u0,
        is-active: true
      }
    )
    (map-set user-session-count user u0)
    (map-set user-calibration-version user u0)
    (var-set total-users (+ (var-get total-users) u1))
    (ok true)
  )
)

;; Record wrist rotations and convert to steps
(define-public (record-rotations (rotations uint) (duration uint))
  (let
    (
      (user tx-sender)
      (profile (unwrap! (map-get? user-profiles user) err-not-found))
      (calibration (get calibration-factor profile))
      (steps (/ rotations calibration))
      (session-id (default-to u0 (map-get? user-session-count user)))
      (new-session-id (+ session-id u1))
      (current-day (/ stacks-block-height u144)) ;; Approximate day (144 blocks per day)
      (daily (default-to 
        { rotations: u0, steps: u0, sessions: u0 } 
        (map-get? daily-stats { user: user, day: current-day })
      ))
    )
    (asserts! (> rotations u0) err-invalid-input)
    (asserts! (get is-active profile) err-unauthorized)
    
    ;; Update user profile
    (map-set user-profiles user
      (merge profile {
        total-rotations: (+ (get total-rotations profile) rotations),
        total-steps: (+ (get total-steps profile) steps),
        last-activity-block: stacks-block-height,
        activity-count: (+ (get activity-count profile) u1)
      })
    )
    
    ;; Record session
    (map-set activity-sessions { user: user, session-id: new-session-id }
      {
        rotations: rotations,
        steps-converted: steps,
        timestamp: stacks-block-height,
        duration: duration,
        calibration-used: calibration
      }
    )
    
    ;; Update session count
    (map-set user-session-count user new-session-id)
    
    ;; Update daily stats
    (map-set daily-stats { user: user, day: current-day }
      {
        rotations: (+ (get rotations daily) rotations),
        steps: (+ (get steps daily) steps),
        sessions: (+ (get sessions daily) u1)
      }
    )
    
    ;; Update global counters
    (var-set total-rotations (+ (var-get total-rotations) rotations))
    (var-set total-steps-calculated (+ (var-get total-steps-calculated) steps))
    
    (ok { session-id: new-session-id, steps-earned: steps })
  )
)

;; Set custom calibration factor for user
(define-public (set-calibration-factor (factor uint) (reason (string-ascii 100)))
  (let
    (
      (user tx-sender)
      (profile (unwrap! (map-get? user-profiles user) err-not-found))
      (current-version (default-to u0 (map-get? user-calibration-version user)))
      (new-version (+ current-version u1))
    )
    (asserts! (> factor u0) err-invalid-input)
    (asserts! (get is-active profile) err-unauthorized)
    
    ;; Update profile with new calibration
    (map-set user-profiles user
      (merge profile { calibration-factor: factor })
    )
    
    ;; Record calibration history
    (map-set calibration-history { user: user, version: new-version }
      {
        factor: factor,
        set-at-block: stacks-block-height,
        reason: reason
      }
    )
    
    ;; Update version counter
    (map-set user-calibration-version user new-version)
    
    (ok true)
  )
)

;; Deactivate user account
(define-public (deactivate-account)
  (let
    (
      (user tx-sender)
      (profile (unwrap! (map-get? user-profiles user) err-not-found))
    )
    (map-set user-profiles user
      (merge profile { is-active: false })
    )
    (ok true)
  )
)

;; Reactivate user account
(define-public (reactivate-account)
  (let
    (
      (user tx-sender)
      (profile (unwrap! (map-get? user-profiles user) err-not-found))
    )
    (map-set user-profiles user
      (merge profile { 
        is-active: true,
        last-activity-block: stacks-block-height
      })
    )
    (ok true)
  )
)

;; Admin function to update global calibration factor
(define-public (update-global-calibration (new-factor uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> new-factor u0) err-invalid-input)
    (var-set global-calibration-factor new-factor)
    (ok true)
  )
)

;; title: wrist-rotation-to-steps-model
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

