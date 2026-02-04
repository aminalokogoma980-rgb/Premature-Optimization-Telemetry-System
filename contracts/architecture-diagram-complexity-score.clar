;; title: architecture-diagram-complexity-score
;; version: 1.0.0
;; summary: Analyzes the gap between architectural planning and actual implementation
;; description: This contract measures the ratio of boxes in architecture diagrams 
;;              versus actual implemented features, helping teams identify bloat.

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-diagram-not-found (err u201))
(define-constant err-invalid-input (err u202))
(define-constant err-unauthorized (err u203))
(define-constant err-already-exists (err u204))

;; Complexity thresholds
(define-constant threshold-healthy u50)
(define-constant threshold-concerning u100)
(define-constant threshold-problematic u200)
(define-constant threshold-critical u400)

;; Complexity ratings
(define-constant rating-excellent u0)
(define-constant rating-good u1)
(define-constant rating-concerning u2)
(define-constant rating-poor u3)
(define-constant rating-critical u4)

;; Weight factors for complexity calculation
(define-constant weight-boxes u10)
(define-constant weight-connections u5)
(define-constant weight-layers u15)

;; Data Variables
(define-data-var total-diagrams uint u0)
(define-data-var total-complexity-warnings uint u0)
(define-data-var next-diagram-id uint u1)

;; Data Maps

;; Store architecture diagram metadata
(define-map diagrams
  { diagram-id: uint }
  {
    owner: principal,
    project-name: (string-ascii 100),
    boxes-count: uint,
    connections-count: uint,
    layers-count: uint,
    features-implemented: uint,
    created-at: uint,
    last-updated: uint,
    active: bool
  }
)

;; Track complexity scores and analytics
(define-map complexity-analytics
  { diagram-id: uint }
  {
    complexity-score: uint,
    bloat-ratio: uint,
    rating: uint,
    warnings-issued: uint,
    last-warning-timestamp: uint
  }
)

;; Map users to their diagrams
(define-map user-diagrams
  { user: principal, index: uint }
  { diagram-id: uint }
)

(define-map user-diagram-count
  { user: principal }
  { count: uint }
)

;; Historical snapshots for trend analysis
(define-map diagram-snapshots
  { diagram-id: uint, snapshot-id: uint }
  {
    boxes: uint,
    features: uint,
    timestamp: uint,
    complexity: uint
  }
)

(define-map diagram-snapshot-count
  { diagram-id: uint }
  { count: uint }
)

;; Private Functions

;; Calculate total complexity score
(define-private (calculate-complexity (boxes uint) (connections uint) (layers uint))
  (+ (* boxes weight-boxes) 
     (+ (* connections weight-connections) 
        (* layers weight-layers)))
)

;; Calculate bloat ratio (complexity per implemented feature)
(define-private (calculate-bloat-ratio (complexity uint) (features uint))
  (if (is-eq features u0)
    u1000  ;; Maximum bloat if no features
    (/ complexity features)
  )
)

;; Determine complexity rating
(define-private (calculate-rating (bloat-ratio uint))
  (if (>= bloat-ratio threshold-critical)
    rating-critical
    (if (>= bloat-ratio threshold-problematic)
      rating-poor
      (if (>= bloat-ratio threshold-concerning)
        rating-concerning
        (if (>= bloat-ratio threshold-healthy)
          rating-good
          rating-excellent
        )
      )
    )
  )
)

;; Public Functions

;; Register a new architecture diagram
(define-public (register-diagram 
    (project-name (string-ascii 100))
    (boxes uint)
    (connections uint)
    (layers uint)
    (features uint))
  (let
    (
      (diagram-id (var-get next-diagram-id))
      (user-count (default-to { count: u0 } (map-get? user-diagram-count { user: tx-sender })))
      (complexity (calculate-complexity boxes connections layers))
      (bloat (calculate-bloat-ratio complexity features))
    )
    (asserts! (> (len project-name) u0) err-invalid-input)
    (asserts! (> boxes u0) err-invalid-input)
    (asserts! (> features u0) err-invalid-input)
    
    ;; Create diagram record
    (map-set diagrams
      { diagram-id: diagram-id }
      {
        owner: tx-sender,
        project-name: project-name,
        boxes-count: boxes,
        connections-count: connections,
        layers-count: layers,
        features-implemented: features,
        created-at: stacks-block-height,
        last-updated: stacks-block-height,
        active: true
      }
    )
    
    ;; Initialize analytics
    (map-set complexity-analytics
      { diagram-id: diagram-id }
      {
        complexity-score: complexity,
        bloat-ratio: bloat,
        rating: (calculate-rating bloat),
        warnings-issued: (if (>= (calculate-rating bloat) rating-concerning) u1 u0),
        last-warning-timestamp: stacks-block-height
      }
    )
    
    ;; Create initial snapshot
    (map-set diagram-snapshots
      { diagram-id: diagram-id, snapshot-id: u0 }
      {
        boxes: boxes,
        features: features,
        timestamp: stacks-block-height,
        complexity: complexity
      }
    )
    
    (map-set diagram-snapshot-count
      { diagram-id: diagram-id }
      { count: u1 }
    )
    
    ;; Link to user
    (map-set user-diagrams
      { user: tx-sender, index: (get count user-count) }
      { diagram-id: diagram-id }
    )
    
    (map-set user-diagram-count
      { user: tx-sender }
      { count: (+ (get count user-count) u1) }
    )
    
    ;; Update globals
    (var-set next-diagram-id (+ diagram-id u1))
    (var-set total-diagrams (+ (var-get total-diagrams) u1))
    
    (if (>= (calculate-rating bloat) rating-concerning)
      (var-set total-complexity-warnings (+ (var-get total-complexity-warnings) u1))
      true
    )
    
    (ok diagram-id)
  )
)

;; Update diagram elements
(define-public (update-diagram-elements 
    (diagram-id uint)
    (boxes uint)
    (connections uint)
    (layers uint))
  (let
    (
      (diagram (unwrap! (map-get? diagrams { diagram-id: diagram-id }) err-diagram-not-found))
      (analytics (unwrap! (map-get? complexity-analytics { diagram-id: diagram-id }) err-diagram-not-found))
      (snapshot-data (default-to { count: u0 } (map-get? diagram-snapshot-count { diagram-id: diagram-id })))
    )
    (asserts! (is-eq (get owner diagram) tx-sender) err-unauthorized)
    (asserts! (get active diagram) err-invalid-input)
    (asserts! (> boxes u0) err-invalid-input)
    
    (let
      (
        (new-complexity (calculate-complexity boxes connections layers))
        (new-bloat (calculate-bloat-ratio new-complexity (get features-implemented diagram)))
        (new-rating (calculate-rating new-bloat))
        (should-warn (>= new-rating rating-concerning))
      )
      ;; Update diagram
      (map-set diagrams
        { diagram-id: diagram-id }
        (merge diagram {
          boxes-count: boxes,
          connections-count: connections,
          layers-count: layers,
          last-updated: stacks-block-height
        })
      )
      
      ;; Update analytics
      (map-set complexity-analytics
        { diagram-id: diagram-id }
        {
          complexity-score: new-complexity,
          bloat-ratio: new-bloat,
          rating: new-rating,
          warnings-issued: (if (and should-warn (< (get rating analytics) rating-concerning))
            (+ (get warnings-issued analytics) u1)
            (get warnings-issued analytics)
          ),
          last-warning-timestamp: (if should-warn stacks-block-height (get last-warning-timestamp analytics))
        }
      )
      
      ;; Create snapshot
      (map-set diagram-snapshots
        { diagram-id: diagram-id, snapshot-id: (get count snapshot-data) }
        {
          boxes: boxes,
          features: (get features-implemented diagram),
          timestamp: stacks-block-height,
          complexity: new-complexity
        }
      )
      
      (map-set diagram-snapshot-count
        { diagram-id: diagram-id }
        { count: (+ (get count snapshot-data) u1) }
      )
      
      (ok { complexity: new-complexity, bloat-ratio: new-bloat, rating: new-rating })
    )
  )
)

;; Update implemented features count
(define-public (update-features-implemented (diagram-id uint) (features uint))
  (let
    (
      (diagram (unwrap! (map-get? diagrams { diagram-id: diagram-id }) err-diagram-not-found))
      (analytics (unwrap! (map-get? complexity-analytics { diagram-id: diagram-id }) err-diagram-not-found))
    )
    (asserts! (is-eq (get owner diagram) tx-sender) err-unauthorized)
    (asserts! (get active diagram) err-invalid-input)
    (asserts! (> features u0) err-invalid-input)
    
    (let
      (
        (new-bloat (calculate-bloat-ratio (get complexity-score analytics) features))
        (new-rating (calculate-rating new-bloat))
      )
      ;; Update diagram
      (map-set diagrams
        { diagram-id: diagram-id }
        (merge diagram {
          features-implemented: features,
          last-updated: stacks-block-height
        })
      )
      
      ;; Update analytics
      (map-set complexity-analytics
        { diagram-id: diagram-id }
        (merge analytics {
          bloat-ratio: new-bloat,
          rating: new-rating
        })
      )
      
      (ok { bloat-ratio: new-bloat, rating: new-rating })
    )
  )
)

;; Deactivate a diagram
(define-public (deactivate-diagram (diagram-id uint))
  (let
    (
      (diagram (unwrap! (map-get? diagrams { diagram-id: diagram-id }) err-diagram-not-found))
    )
    (asserts! (is-eq (get owner diagram) tx-sender) err-unauthorized)
    
    (map-set diagrams
      { diagram-id: diagram-id }
      (merge diagram { active: false })
    )
    
    (ok true)
  )
)

;; Read-Only Functions

;; Get diagram details
(define-read-only (get-diagram (diagram-id uint))
  (map-get? diagrams { diagram-id: diagram-id })
)

;; Get complexity analytics
(define-read-only (get-complexity-analytics (diagram-id uint))
  (map-get? complexity-analytics { diagram-id: diagram-id })
)

;; Get snapshot
(define-read-only (get-snapshot (diagram-id uint) (snapshot-id uint))
  (map-get? diagram-snapshots { diagram-id: diagram-id, snapshot-id: snapshot-id })
)

;; Get snapshot count
(define-read-only (get-snapshot-count (diagram-id uint))
  (default-to { count: u0 } (map-get? diagram-snapshot-count { diagram-id: diagram-id }))
)

;; Get global statistics
(define-read-only (get-global-stats)
  {
    total-diagrams: (var-get total-diagrams),
    total-warnings: (var-get total-complexity-warnings),
    next-diagram-id: (var-get next-diagram-id)
  }
)

;; Get user diagram count
(define-read-only (get-user-diagram-count (user principal))
  (default-to { count: u0 } (map-get? user-diagram-count { user: user }))
)

;; Get user diagram by index
(define-read-only (get-user-diagram (user principal) (index uint))
  (map-get? user-diagrams { user: user, index: index })
)

;; Evaluate complexity for given parameters
(define-read-only (evaluate-complexity 
    (boxes uint)
    (connections uint)
    (layers uint)
    (features uint))
  (let
    (
      (complexity (calculate-complexity boxes connections layers))
      (bloat (calculate-bloat-ratio complexity features))
      (rating (calculate-rating bloat))
    )
    {
      complexity-score: complexity,
      bloat-ratio: bloat,
      rating: rating,
      is-problematic: (>= rating rating-concerning),
      recommendation: (if (>= rating rating-critical)
        "CRITICAL: Massive diagram bloat - consider simplifying architecture"
        (if (>= rating rating-poor)
          "POOR: Excessive complexity - reduce boxes or implement more features"
          (if (>= rating rating-concerning)
            "CONCERNING: Architecture complexity growing - monitor carefully"
            (if (>= rating rating-good)
              "GOOD: Reasonable complexity for feature count"
              "EXCELLENT: Well-balanced architecture and implementation"
            )
          )
        )
      )
    }
  )
)
