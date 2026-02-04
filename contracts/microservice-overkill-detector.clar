;; title: microservice-overkill-detector
;; version: 1.0.0
;; summary: Detects when microservice architectures exceed reasonable complexity thresholds
;; description: This contract monitors microservice counts, tracks features, and alerts 
;;              when architecture complexity outpaces actual project requirements.

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-project-not-found (err u101))
(define-constant err-invalid-input (err u102))
(define-constant err-project-exists (err u103))
(define-constant err-unauthorized (err u104))

;; Thresholds for overkill detection
(define-constant threshold-low u5)
(define-constant threshold-medium u15)
(define-constant threshold-high u30)
(define-constant threshold-critical u50)

;; Alert severity levels
(define-constant severity-none u0)
(define-constant severity-low u1)
(define-constant severity-medium u2)
(define-constant severity-high u3)
(define-constant severity-critical u4)

;; Data Variables
(define-data-var total-projects uint u0)
(define-data-var total-alerts-issued uint u0)
(define-data-var next-project-id uint u1)

;; Data Maps

;; Store project information
(define-map projects
  { project-id: uint }
  {
    owner: principal,
    name: (string-ascii 100),
    microservice-count: uint,
    feature-count: uint,
    created-at: uint,
    last-updated: uint,
    active: bool
  }
)

;; Track alerts for each project
(define-map project-alerts
  { project-id: uint }
  {
    total-alerts: uint,
    last-alert-level: uint,
    last-alert-timestamp: uint,
    overkill-score: uint
  }
)

;; Map principal to their project IDs
(define-map user-projects
  { user: principal, index: uint }
  { project-id: uint }
)

(define-map user-project-count
  { user: principal }
  { count: uint }
)

;; Private Functions

;; Calculate overkill score based on microservice to feature ratio
(define-private (calculate-overkill-score (microservices uint) (features uint))
  (if (is-eq features u0)
    u100  ;; Maximum overkill if no features implemented
    (let
      (
        (ratio (/ (* microservices u100) features))
      )
      (if (> ratio u100)
        u100
        ratio
      )
    )
  )
)

;; Determine alert severity based on microservice count
(define-private (calculate-severity (microservice-count uint))
  (if (>= microservice-count threshold-critical)
    severity-critical
    (if (>= microservice-count threshold-high)
      severity-high
      (if (>= microservice-count threshold-medium)
        severity-medium
        (if (>= microservice-count threshold-low)
          severity-low
          severity-none
        )
      )
    )
  )
)

;; Public Functions

;; Register a new project for monitoring
(define-public (register-project (name (string-ascii 100)) (initial-microservices uint) (initial-features uint))
  (let
    (
      (project-id (var-get next-project-id))
      (user-count (default-to { count: u0 } (map-get? user-project-count { user: tx-sender })))
    )
    (asserts! (> (len name) u0) err-invalid-input)
    (asserts! (> initial-features u0) err-invalid-input)
    
    ;; Create project record
    (map-set projects
      { project-id: project-id }
      {
        owner: tx-sender,
        name: name,
        microservice-count: initial-microservices,
        feature-count: initial-features,
        created-at: stacks-block-height,
        last-updated: stacks-block-height,
        active: true
      }
    )
    
    ;; Initialize alert tracking
    (map-set project-alerts
      { project-id: project-id }
      {
        total-alerts: u0,
        last-alert-level: severity-none,
        last-alert-timestamp: stacks-block-height,
        overkill-score: (calculate-overkill-score initial-microservices initial-features)
      }
    )
    
    ;; Link project to user
    (map-set user-projects
      { user: tx-sender, index: (get count user-count) }
      { project-id: project-id }
    )
    
    (map-set user-project-count
      { user: tx-sender }
      { count: (+ (get count user-count) u1) }
    )
    
    ;; Update global counters
    (var-set next-project-id (+ project-id u1))
    (var-set total-projects (+ (var-get total-projects) u1))
    
    (ok project-id)
  )
)

;; Update microservice count for a project
(define-public (update-microservice-count (project-id uint) (new-count uint))
  (let
    (
      (project (unwrap! (map-get? projects { project-id: project-id }) err-project-not-found))
      (alerts (unwrap! (map-get? project-alerts { project-id: project-id }) err-project-not-found))
    )
    (asserts! (is-eq (get owner project) tx-sender) err-unauthorized)
    (asserts! (get active project) err-invalid-input)
    
    (let
      (
        (new-overkill-score (calculate-overkill-score new-count (get feature-count project)))
        (new-severity (calculate-severity new-count))
        (should-alert (> new-severity (get last-alert-level alerts)))
      )
      ;; Update project
      (map-set projects
        { project-id: project-id }
        (merge project {
          microservice-count: new-count,
          last-updated: stacks-block-height
        })
      )
      
      ;; Update alerts if severity increased
      (map-set project-alerts
        { project-id: project-id }
        {
          total-alerts: (if should-alert (+ (get total-alerts alerts) u1) (get total-alerts alerts)),
          last-alert-level: new-severity,
          last-alert-timestamp: stacks-block-height,
          overkill-score: new-overkill-score
        }
      )
      
      (if should-alert
        (var-set total-alerts-issued (+ (var-get total-alerts-issued) u1))
        true
      )
      
      (ok { new-severity: new-severity, overkill-score: new-overkill-score, alert-issued: should-alert })
    )
  )
)

;; Update feature count for a project
(define-public (update-feature-count (project-id uint) (new-count uint))
  (let
    (
      (project (unwrap! (map-get? projects { project-id: project-id }) err-project-not-found))
      (alerts (unwrap! (map-get? project-alerts { project-id: project-id }) err-project-not-found))
    )
    (asserts! (is-eq (get owner project) tx-sender) err-unauthorized)
    (asserts! (get active project) err-invalid-input)
    (asserts! (> new-count u0) err-invalid-input)
    
    (let
      (
        (new-overkill-score (calculate-overkill-score (get microservice-count project) new-count))
      )
      ;; Update project
      (map-set projects
        { project-id: project-id }
        (merge project {
          feature-count: new-count,
          last-updated: stacks-block-height
        })
      )
      
      ;; Update overkill score
      (map-set project-alerts
        { project-id: project-id }
        (merge alerts { overkill-score: new-overkill-score })
      )
      
      (ok new-overkill-score)
    )
  )
)

;; Deactivate a project
(define-public (deactivate-project (project-id uint))
  (let
    (
      (project (unwrap! (map-get? projects { project-id: project-id }) err-project-not-found))
    )
    (asserts! (is-eq (get owner project) tx-sender) err-unauthorized)
    
    (map-set projects
      { project-id: project-id }
      (merge project { active: false })
    )
    
    (ok true)
  )
)

;; Read-Only Functions

;; Get project details
(define-read-only (get-project (project-id uint))
  (map-get? projects { project-id: project-id })
)

;; Get project alerts
(define-read-only (get-project-alerts (project-id uint))
  (map-get? project-alerts { project-id: project-id })
)

;; Get global statistics
(define-read-only (get-global-stats)
  {
    total-projects: (var-get total-projects),
    total-alerts: (var-get total-alerts-issued),
    next-project-id: (var-get next-project-id)
  }
)

;; Get user's project count
(define-read-only (get-user-project-count (user principal))
  (default-to { count: u0 } (map-get? user-project-count { user: user }))
)

;; Get user's project by index
(define-read-only (get-user-project (user principal) (index uint))
  (map-get? user-projects { user: user, index: index })
)

;; Check if microservice count is overkill for given features
(define-read-only (check-overkill (microservices uint) (features uint))
  (let
    (
      (score (calculate-overkill-score microservices features))
      (severity (calculate-severity microservices))
    )
    {
      overkill-score: score,
      severity: severity,
      is-overkill: (>= severity severity-medium),
      message: (if (>= severity severity-critical)
        "CRITICAL: Extreme microservice overkill detected!"
        (if (>= severity severity-high)
          "HIGH: Significant architectural over-engineering"
          (if (>= severity severity-medium)
            "MEDIUM: Moderate over-complexity detected"
            (if (>= severity severity-low)
              "LOW: Slight concern about service count"
              "OK: Architecture seems reasonable"
            )
          )
        )
      )
    }
  )
)
