;; Marketplace Router Contract
;; Facilitates trades, enforces game royalties, and prevents double-spending

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-authorized (err u201))
(define-constant err-listing-not-found (err u202))
(define-constant err-already-listed (err u203))
(define-constant err-insufficient-payment (err u204))
(define-constant err-offer-not-found (err u205))

;; Listing status
(define-constant status-active u1)
(define-constant status-sold u2)
(define-constant status-cancelled u3)

;; Fee percentage
(define-constant marketplace-fee-percentage u2)

;; Data Variables
(define-data-var listing-counter uint u0)
(define-data-var offer-counter uint u0)
(define-data-var total-volume uint u0)

;; Data Maps

;; Listings
(define-map listings
  uint
  {
    listing-id: uint,
    item-id: uint,
    seller: principal,
    price: uint,
    status: uint,
    listed-at: uint
  }
)

;; Item to listing
(define-map item-listings
  uint
  uint
)

;; Offers
(define-map offers
  uint
  {
    offer-id: uint,
    listing-id: uint,
    buyer: principal,
    offer-price: uint,
    status: uint,
    created-at: uint
  }
)

;; Listing offers
(define-map listing-offers
  uint
  (list 50 uint)
)

;; Sales history
(define-map sales-history
  uint
  (list 100 {
    item-id: uint,
    seller: principal,
    buyer: principal,
    price: uint,
    timestamp: uint
  })
)

;; Read-only functions

(define-read-only (get-listing (listing-id uint))
  (map-get? listings listing-id)
)

(define-read-only (get-item-listing (item-id uint))
  (map-get? item-listings item-id)
)

(define-read-only (get-offer (offer-id uint))
  (map-get? offers offer-id)
)

(define-read-only (get-listing-offers (listing-id uint))
  (default-to (list) (map-get? listing-offers listing-id))
)

(define-read-only (get-total-volume)
  (var-get total-volume)
)

(define-read-only (calculate-fees (price uint) (royalty-percentage uint))
  (let
    (
      (marketplace-fee (/ (* price marketplace-fee-percentage) u100))
      (royalty (/ (* price royalty-percentage) u100))
    )
    {
      marketplace-fee: marketplace-fee,
      royalty: royalty,
      seller-amount: (- price (+ marketplace-fee royalty))
    }
  )
)

;; Public functions

;; List item
(define-public (list-item (item-id uint) (price uint))
  (let
    (
      (listing-id (+ (var-get listing-counter) u1))
      (caller tx-sender)
    )
    (asserts! (is-none (map-get? item-listings item-id)) err-already-listed)
    (asserts! (> price u0) err-insufficient-payment)
    
    (map-set listings listing-id {
      listing-id: listing-id,
      item-id: item-id,
      seller: caller,
      price: price,
      status: status-active,
      listed-at: stacks-block-height
    })
    
    (map-set item-listings item-id listing-id)
    (var-set listing-counter listing-id)
    
    (ok listing-id)
  )
)

;; Cancel listing
(define-public (cancel-listing (listing-id uint))
  (let
    (
      (listing-data (unwrap! (map-get? listings listing-id) err-listing-not-found))
      (caller tx-sender)
    )
    (asserts! (is-eq (get seller listing-data) caller) err-not-authorized)
    (asserts! (is-eq (get status listing-data) status-active) err-listing-not-found)
    
    (map-set listings listing-id
      (merge listing-data { status: status-cancelled })
    )
    
    (map-delete item-listings (get item-id listing-data))
    
    (ok true)
  )
)

;; Purchase item
(define-public (purchase-item (listing-id uint) (payment uint) (royalty-percentage uint))
  (let
    (
      (listing-data (unwrap! (map-get? listings listing-id) err-listing-not-found))
      (caller tx-sender)
      (fees (calculate-fees (get price listing-data) royalty-percentage))
    )
    (asserts! (is-eq (get status listing-data) status-active) err-listing-not-found)
    (asserts! (>= payment (get price listing-data)) err-insufficient-payment)
    
    ;; Update listing
    (map-set listings listing-id
      (merge listing-data { status: status-sold })
    )
    
    ;; Remove from active
    (map-delete item-listings (get item-id listing-data))
    
    ;; Update volume
    (var-set total-volume (+ (var-get total-volume) (get price listing-data)))
    
    ;; Record sale in history
    (match (map-get? sales-history (get item-id listing-data))
      history
        (map-set sales-history (get item-id listing-data)
          (unwrap-panic (as-max-len?
            (append history {
              item-id: (get item-id listing-data),
              seller: (get seller listing-data),
              buyer: caller,
              price: (get price listing-data),
              timestamp: stacks-block-height
            })
            u100
          ))
        )
      (map-set sales-history (get item-id listing-data) (list {
        item-id: (get item-id listing-data),
        seller: (get seller listing-data),
        buyer: caller,
        price: (get price listing-data),
        timestamp: stacks-block-height
      }))
    )
    
    (ok fees)
  )
)

;; Make offer
(define-public (make-offer (listing-id uint) (offer-price uint))
  (let
    (
      (offer-id (+ (var-get offer-counter) u1))
      (caller tx-sender)
      (listing-data (unwrap! (map-get? listings listing-id) err-listing-not-found))
    )
    (asserts! (is-eq (get status listing-data) status-active) err-listing-not-found)
    (asserts! (> offer-price u0) err-insufficient-payment)
    
    (map-set offers offer-id {
      offer-id: offer-id,
      listing-id: listing-id,
      buyer: caller,
      offer-price: offer-price,
      status: status-active,
      created-at: stacks-block-height
    })
    
    (map-set listing-offers listing-id
      (unwrap-panic (as-max-len?
        (append (get-listing-offers listing-id) offer-id)
        u50
      ))
    )
    
    (var-set offer-counter offer-id)
    
    (ok offer-id)
  )
)

;; Accept offer
(define-public (accept-offer (offer-id uint) (royalty-percentage uint))
  (let
    (
      (offer-data (unwrap! (map-get? offers offer-id) err-offer-not-found))
      (listing-data (unwrap! (map-get? listings (get listing-id offer-data)) err-listing-not-found))
      (caller tx-sender)
      (fees (calculate-fees (get offer-price offer-data) royalty-percentage))
    )
    (asserts! (is-eq (get seller listing-data) caller) err-not-authorized)
    (asserts! (is-eq (get status listing-data) status-active) err-listing-not-found)
    
    ;; Update listing
    (map-set listings (get listing-id offer-data)
      (merge listing-data { status: status-sold })
    )
    
    ;; Update offer
    (map-set offers offer-id
      (merge offer-data { status: status-sold })
    )
    
    ;; Remove from active
    (map-delete item-listings (get item-id listing-data))
    
    ;; Update volume
    (var-set total-volume (+ (var-get total-volume) (get offer-price offer-data)))
    
    (ok fees)
  )
)

;; title: marketplace-router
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

