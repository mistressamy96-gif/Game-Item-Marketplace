;; Item NFT Contract
;; Mints game items with stats, rarity, and game-specific metadata

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-item-not-found (err u102))
(define-constant err-not-item-owner (err u103))
(define-constant err-invalid-rarity (err u104))
(define-constant err-already-exists (err u105))

;; Rarity constants
(define-constant rarity-common u1)
(define-constant rarity-uncommon u2)
(define-constant rarity-rare u3)
(define-constant rarity-epic u4)
(define-constant rarity-legendary u5)

;; Data Variables
(define-data-var item-counter uint u0)
(define-data-var game-counter uint u0)

;; Data Maps

;; Game registry
(define-map games
  uint
  {
    game-id: uint,
    developer: principal,
    game-name: (string-ascii 50),
    royalty-percentage: uint,
    registered-at: uint
  }
)

;; Item NFTs
(define-map items
  uint
  {
    item-id: uint,
    owner: principal,
    game-id: uint,
    rarity: uint,
    attack: uint,
    defense: uint,
    speed: uint,
    level: uint,
    metadata-hash: (buff 32),
    minted-at: uint
  }
)

;; Item ownership
(define-map item-owners
  uint
  principal
)

;; Transfer history
(define-map transfer-history
  uint
  (list 30 {
    from: principal,
    to: principal,
    timestamp: uint
  })
)

;; Player items
(define-map player-items
  principal
  (list 200 uint)
)

;; Game items
(define-map game-items
  uint
  (list 500 uint)
)

;; Read-only functions

(define-read-only (get-game (game-id uint))
  (map-get? games game-id)
)

(define-read-only (get-item (item-id uint))
  (map-get? items item-id)
)

(define-read-only (get-item-owner (item-id uint))
  (map-get? item-owners item-id)
)

(define-read-only (get-transfer-history (item-id uint))
  (default-to (list) (map-get? transfer-history item-id))
)

(define-read-only (get-player-items (player principal))
  (default-to (list) (map-get? player-items player))
)

(define-read-only (get-game-items (game-id uint))
  (default-to (list) (map-get? game-items game-id))
)

(define-read-only (get-total-items)
  (var-get item-counter)
)

;; Public functions

;; Register game
(define-public (register-game
  (game-name (string-ascii 50))
  (royalty-percentage uint)
  )
  (let
    (
      (game-id (+ (var-get game-counter) u1))
      (caller tx-sender)
    )
    (asserts! (<= royalty-percentage u10) err-invalid-rarity)
    
    (map-set games game-id {
      game-id: game-id,
      developer: caller,
      game-name: game-name,
      royalty-percentage: royalty-percentage,
      registered-at: stacks-block-height
    })
    
    (var-set game-counter game-id)
    (ok game-id)
  )
)

;; Mint item
(define-public (mint-item
  (recipient principal)
  (game-id uint)
  (rarity uint)
  (attack uint)
  (defense uint)
  (speed uint)
  (metadata-hash (buff 32))
  )
  (let
    (
      (item-id (+ (var-get item-counter) u1))
      (caller tx-sender)
      (game-data (unwrap! (map-get? games game-id) err-item-not-found))
    )
    ;; Validations
    (asserts! (is-eq caller (get developer game-data)) err-not-authorized)
    (asserts! (and (>= rarity u1) (<= rarity u5)) err-invalid-rarity)
    
    ;; Create item
    (map-set items item-id {
      item-id: item-id,
      owner: recipient,
      game-id: game-id,
      rarity: rarity,
      attack: attack,
      defense: defense,
      speed: speed,
      level: u1,
      metadata-hash: metadata-hash,
      minted-at: stacks-block-height
    })
    
    ;; Set owner
    (map-set item-owners item-id recipient)
    
    ;; Initialize history
    (map-set transfer-history item-id (list {
      from: caller,
      to: recipient,
      timestamp: stacks-block-height
    }))
    
    ;; Add to player items
    (map-set player-items recipient
      (unwrap-panic (as-max-len?
        (append (get-player-items recipient) item-id)
        u200
      ))
    )
    
    ;; Add to game items
    (map-set game-items game-id
      (unwrap-panic (as-max-len?
        (append (get-game-items game-id) item-id)
        u500
      ))
    )
    
    (var-set item-counter item-id)
    (ok item-id)
  )
)

;; Transfer item
(define-public (transfer-item (item-id uint) (recipient principal))
  (let
    (
      (caller tx-sender)
      (item-data (unwrap! (map-get? items item-id) err-item-not-found))
      (current-history (get-transfer-history item-id))
    )
    (asserts! (is-eq (get owner item-data) caller) err-not-item-owner)
    
    ;; Update item
    (map-set items item-id
      (merge item-data { owner: recipient })
    )
    
    ;; Update owner
    (map-set item-owners item-id recipient)
    
    ;; Update history
    (map-set transfer-history item-id
      (unwrap-panic (as-max-len?
        (append current-history {
          from: caller,
          to: recipient,
          timestamp: stacks-block-height
        })
        u30
      ))
    )
    
    ;; Update player items
    (map-set player-items recipient
      (unwrap-panic (as-max-len?
        (append (get-player-items recipient) item-id)
        u200
      ))
    )
    
    (ok true)
  )
)

;; Upgrade item
(define-public (upgrade-item (item-id uint) (new-level uint))
  (let
    (
      (caller tx-sender)
      (item-data (unwrap! (map-get? items item-id) err-item-not-found))
    )
    (asserts! (is-eq (get owner item-data) caller) err-not-item-owner)
    
    (map-set items item-id
      (merge item-data { level: new-level })
    )
    
    (ok true)
  )
)

;; Burn item
(define-public (burn-item (item-id uint))
  (let
    (
      (caller tx-sender)
      (item-data (unwrap! (map-get? items item-id) err-item-not-found))
    )
    (asserts! (is-eq (get owner item-data) caller) err-not-item-owner)
    
    (map-delete items item-id)
    (map-delete item-owners item-id)
    
    (ok true)
  )
)

;; title: item-nft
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

