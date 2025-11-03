;; Achievement Badge Inflation Index
;; Tracks rarity decay of 'Personal Bests' to maintain achievement value over time

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-invalid-input (err u202))
(define-constant err-already-exists (err u203))
(define-constant err-unauthorized (err u204))
(define-constant err-insufficient-badges (err u205))

;; Badge rarity levels
(define-constant rarity-common u1)
(define-constant rarity-uncommon u2)
(define-constant rarity-rare u3)
(define-constant rarity-epic u4)
(define-constant rarity-legendary u5)

;; Inflation thresholds
(define-constant inflation-threshold-low u100)
(define-constant inflation-threshold-medium u500)
(define-constant inflation-threshold-high u1000)

;; Data Variables
(define-data-var total-badges-created uint u0)
(define-data-var total-badges-awarded uint u0)
(define-data-var total-badge-holders uint u0)
(define-data-var next-badge-id uint u1)

;; Data Maps

;; Badge definition
(define-map badges
  uint
  {
    name: (string-ascii 50),
    description: (string-ascii 200),
    rarity-level: uint,
    created-at: uint,
    creator: principal,
    total-awarded: uint,
    max-supply: uint,
    is-active: bool
  }
)

;; User badge ownership
(define-map user-badges
  { user: principal, badge-id: uint }
  {
    awarded-at: uint,
    achievement-value: uint,
    milestone-reached: uint,
    is-personal-best: bool
  }
)

;; Badge count per user
(define-map user-badge-count
  principal
  uint
)

;; Personal best records
(define-map personal-bests
  { user: principal, category: (string-ascii 50) }
  {
    value: uint,
    achieved-at: uint,
    badge-id: uint,
    times-beaten: uint
  }
)

;; Rarity inflation tracking
(define-map rarity-inflation
  uint
  {
    current-supply: uint,
    inflation-rate: uint,
    last-updated: uint,
    adjustment-factor: uint
  }
)

;; Achievement categories
(define-map achievement-categories
  (string-ascii 50)
  {
    total-achievements: uint,
    average-value: uint,
    is-active: bool
  }
)

;; User achievement statistics
(define-map user-achievement-stats
  principal
  {
    total-badges: uint,
    total-personal-bests: uint,
    highest-rarity: uint,
    achievement-score: uint,
    last-achievement: uint
  }
)

;; Badge rarity distribution
(define-map rarity-distribution
  uint
  uint
)

;; Read-only functions

(define-read-only (get-badge (badge-id uint))
  (ok (map-get? badges badge-id))
)

(define-read-only (get-user-badge (user principal) (badge-id uint))
  (ok (map-get? user-badges { user: user, badge-id: badge-id }))
)

(define-read-only (get-user-badge-count (user principal))
  (ok (default-to u0 (map-get? user-badge-count user)))
)

(define-read-only (get-personal-best (user principal) (category (string-ascii 50)))
  (ok (map-get? personal-bests { user: user, category: category }))
)

(define-read-only (get-rarity-inflation (rarity-level uint))
  (ok (map-get? rarity-inflation rarity-level))
)

(define-read-only (get-achievement-category (category (string-ascii 50)))
  (ok (map-get? achievement-categories category))
)

(define-read-only (get-user-stats (user principal))
  (ok (map-get? user-achievement-stats user))
)

(define-read-only (get-total-badges-created)
  (ok (var-get total-badges-created))
)

(define-read-only (get-total-badges-awarded)
  (ok (var-get total-badges-awarded))
)

(define-read-only (get-total-badge-holders)
  (ok (var-get total-badge-holders))
)

(define-read-only (get-rarity-distribution (rarity-level uint))
  (ok (default-to u0 (map-get? rarity-distribution rarity-level)))
)

(define-read-only (calculate-badge-value (rarity-level uint) (total-awarded uint))
  (let
    (
      (base-value (* rarity-level u1000))
      (scarcity-bonus (if (< total-awarded u10) u500 
                       (if (< total-awarded u50) u300
                       (if (< total-awarded u100) u100 u0))))
    )
    (ok (+ base-value scarcity-bonus))
  )
)

;; Public functions

;; Create new badge
(define-public (create-badge 
    (name (string-ascii 50)) 
    (description (string-ascii 200)) 
    (rarity-level uint)
    (max-supply uint)
  )
  (let
    (
      (badge-id (var-get next-badge-id))
    )
    (asserts! (and (>= rarity-level rarity-common) (<= rarity-level rarity-legendary)) err-invalid-input)
    (asserts! (> max-supply u0) err-invalid-input)
    
    (map-set badges badge-id
      {
        name: name,
        description: description,
        rarity-level: rarity-level,
        created-at: stacks-block-height,
        creator: tx-sender,
        total-awarded: u0,
        max-supply: max-supply,
        is-active: true
      }
    )
    
    ;; Initialize rarity inflation tracking if not exists
    (if (is-none (map-get? rarity-inflation rarity-level))
      (map-set rarity-inflation rarity-level
        {
          current-supply: u0,
          inflation-rate: u100,
          last-updated: stacks-block-height,
          adjustment-factor: u100
        }
      )
      true
    )
    
    ;; Update rarity distribution
    (map-set rarity-distribution rarity-level 
      (+ (default-to u0 (map-get? rarity-distribution rarity-level)) u1)
    )
    
    (var-set next-badge-id (+ badge-id u1))
    (var-set total-badges-created (+ (var-get total-badges-created) u1))
    
    (ok badge-id)
  )
)

;; Award badge to user
(define-public (award-badge (user principal) (badge-id uint) (milestone uint) (is-pb bool))
  (let
    (
      (badge (unwrap! (map-get? badges badge-id) err-not-found))
      (current-count (default-to u0 (map-get? user-badge-count user)))
      (user-stats (default-to 
        { total-badges: u0, total-personal-bests: u0, highest-rarity: u0, achievement-score: u0, last-achievement: u0 }
        (map-get? user-achievement-stats user)
      ))
      (badge-value (unwrap! (calculate-badge-value (get rarity-level badge) (get total-awarded badge)) err-invalid-input))
    )
    (asserts! (get is-active badge) err-unauthorized)
    (asserts! (< (get total-awarded badge) (get max-supply badge)) err-insufficient-badges)
    (asserts! (is-none (map-get? user-badges { user: user, badge-id: badge-id })) err-already-exists)
    
    ;; Award badge to user
    (map-set user-badges { user: user, badge-id: badge-id }
      {
        awarded-at: stacks-block-height,
        achievement-value: badge-value,
        milestone-reached: milestone,
        is-personal-best: is-pb
      }
    )
    
    ;; Update badge stats
    (map-set badges badge-id
      (merge badge { total-awarded: (+ (get total-awarded badge) u1) })
    )
    
    ;; Update user badge count
    (map-set user-badge-count user (+ current-count u1))
    
    ;; Update user stats
    (map-set user-achievement-stats user
      {
        total-badges: (+ (get total-badges user-stats) u1),
        total-personal-bests: (if is-pb (+ (get total-personal-bests user-stats) u1) (get total-personal-bests user-stats)),
        highest-rarity: (if (> (get rarity-level badge) (get highest-rarity user-stats)) 
                         (get rarity-level badge) 
                         (get highest-rarity user-stats)),
        achievement-score: (+ (get achievement-score user-stats) badge-value),
        last-achievement: stacks-block-height
      }
    )
    
    ;; Update rarity inflation
    (let
      (
        (rarity (get rarity-level badge))
        (inflation-data (unwrap! (map-get? rarity-inflation rarity) err-not-found))
      )
      (map-set rarity-inflation rarity
        (merge inflation-data {
          current-supply: (+ (get current-supply inflation-data) u1),
          last-updated: stacks-block-height
        })
      )
    )
    
    (var-set total-badges-awarded (+ (var-get total-badges-awarded) u1))
    (if (is-eq current-count u0)
      (var-set total-badge-holders (+ (var-get total-badge-holders) u1))
      true
    )
    
    (ok true)
  )
)

;; Record personal best
(define-public (record-personal-best (category (string-ascii 50)) (value uint) (badge-id uint))
  (let
    (
      (user tx-sender)
      (existing-pb (map-get? personal-bests { user: user, category: category }))
      (category-data (default-to 
        { total-achievements: u0, average-value: u0, is-active: true }
        (map-get? achievement-categories category)
      ))
    )
    (asserts! (> value u0) err-invalid-input)
    
    (match existing-pb
      pb-record
      (begin
        (asserts! (> value (get value pb-record)) err-invalid-input)
        (map-set personal-bests { user: user, category: category }
          {
            value: value,
            achieved-at: stacks-block-height,
            badge-id: badge-id,
            times-beaten: (+ (get times-beaten pb-record) u1)
          }
        )
      )
      (map-set personal-bests { user: user, category: category }
        {
          value: value,
          achieved-at: stacks-block-height,
          badge-id: badge-id,
          times-beaten: u0
        }
      )
    )
    
    ;; Update category stats
    (map-set achievement-categories category
      (merge category-data {
        total-achievements: (+ (get total-achievements category-data) u1)
      })
    )
    
    (ok true)
  )
)

;; Update inflation rate for rarity level
(define-public (update-inflation-rate (rarity-level uint) (new-rate uint))
  (let
    (
      (inflation-data (unwrap! (map-get? rarity-inflation rarity-level) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> new-rate u0) err-invalid-input)
    
    (map-set rarity-inflation rarity-level
      (merge inflation-data {
        inflation-rate: new-rate,
        last-updated: stacks-block-height
      })
    )
    (ok true)
  )
)

;; Deactivate badge
(define-public (deactivate-badge (badge-id uint))
  (let
    (
      (badge (unwrap! (map-get? badges badge-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get creator badge)) err-unauthorized)
    (map-set badges badge-id
      (merge badge { is-active: false })
    )
    (ok true)
  )
)

;; Reactivate badge
(define-public (reactivate-badge (badge-id uint))
  (let
    (
      (badge (unwrap! (map-get? badges badge-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get creator badge)) err-unauthorized)
    (map-set badges badge-id
      (merge badge { is-active: true })
    )
    (ok true)
  )
)

;; title: achievement-badge-inflation-index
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

