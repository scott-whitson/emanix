;;; emanix-modeline.el --- system status for the EWM tab-bar panel -*- lexical-binding: t; -*-

;; Status segments for the frame-global tab bar: wifi, cpu, ram, gpu, volume,
;; battery, clock. Only volume forks: under EWM every subprocess also costs an
;; xdg-activation token and a journal line, so the render reads sysfs and procfs.

(defvar emanix/modeline-interval 1
  "Seconds between status refreshes.")

(defvar emanix/modeline-probe-interval 15
  "Seconds between volume probes, the one segment that needs a subprocess.")

(defvar emanix/modeline-threshold 75
  "Percent above which the cpu, ram and gpu segments are shown.")

(defvar emanix/modeline-battery-hide-capacity 99
  "Hide the battery segment at or above this capacity when not charging.")

(defvar emanix/modeline-extra-segments nil
  "Functions contributing extra status segments, for a consumer to add to.
Each is called with no arguments and returns a string, or nil to show
nothing.  They render after gpu and before volume.")

(defvar emanix/modeline-status ""
  "Cached status string displayed by `emanix/tab-bar-status'.")

(defvar emanix/modeline--timer nil)
(defvar emanix/modeline--probe-timer nil)
(defvar emanix/modeline--gpu-file nil
  "The amdgpu busy-percent sysfs path, or nil.  Set when the mode starts.")
(defvar emanix/modeline--battery-dir nil
  "The BAT* sysfs directory, or nil.  Set when the mode starts.")
(defvar emanix/modeline--wifi-dev nil
  "The wireless interface name, or nil.  Set when the mode starts.")
(defvar emanix/modeline--wifi-status nil
  "Rendered wireless segment, or nil.")
(defvar emanix/modeline--prev-cpu nil
  "Cons of (idle . total) jiffies from the previous sample.")
(defvar emanix/modeline--volume nil
  "Volume percent from the last wpctl poll, or the string \"mute\".")

(defun emanix/modeline--slurp (file)
  "Return the trimmed contents of FILE."
  (with-temp-buffer
    (insert-file-contents file)
    (string-trim (buffer-string))))

(defun emanix/modeline--cpu ()
  "CPU busy percent since the last sample (0 on the first)."
  (let* ((fields (with-temp-buffer
                   (insert-file-contents "/proc/stat")
                   (mapcar #'string-to-number
                           (cdr (split-string
                                 (buffer-substring (point-min) (line-end-position)))))))
         ;; idle = idle + iowait
         (idle (+ (nth 3 fields) (nth 4 fields)))
         (total (apply #'+ fields))
         (prev emanix/modeline--prev-cpu))
    (setq emanix/modeline--prev-cpu (cons idle total))
    (if (and prev (> (- total (cdr prev)) 0))
        (round (* 100 (- 1.0 (/ (float (- idle (car prev)))
                                (- total (cdr prev))))))
      0)))

(defun emanix/modeline--ram ()
  "RAM used percent, by MemAvailable."
  (with-temp-buffer
    (insert-file-contents "/proc/meminfo")
    (let ((total (and (re-search-forward "MemTotal:\\s-+\\([0-9]+\\)" nil t)
                      (string-to-number (match-string 1))))
          (avail (and (re-search-forward "MemAvailable:\\s-+\\([0-9]+\\)" nil t)
                      (string-to-number (match-string 1)))))
      (when (and total avail (> total 0))
        (round (* 100 (- 1.0 (/ (float avail) total))))))))

(defun emanix/modeline--gpu ()
  "GPU busy percent from amdgpu sysfs, or nil."
  (when emanix/modeline--gpu-file
    (string-to-number (emanix/modeline--slurp emanix/modeline--gpu-file))))

(defun emanix/modeline--clock ()
  "Day, weekday, and 12-hour time; a trailing period marks PM."
  (concat (format-time-string "%e %a %I:%M")
          (if (>= (string-to-number (format-time-string "%H")) 12) "." "")))

(defun emanix/modeline--battery ()
  "Battery status, or nil when the machine is full and idle."
  (when-let* ((bat emanix/modeline--battery-dir))
    (let ((status (emanix/modeline--slurp (expand-file-name "status" bat)))
          (capacity (string-to-number
                     (emanix/modeline--slurp (expand-file-name "capacity" bat)))))
      (when (or (member status '("Charging" "Discharging"))
                (< capacity emanix/modeline-battery-hide-capacity))
        (format "%s %s%%"
                (if (string= status "Charging")
                    "󰂄"
                  ;; One icon per ten percent, empty first.
                  (aref ["󰂎" "󰁺" "󰁻" "󰁼" "󰁽" "󰁾" "󰁿" "󰂀" "󰂁" "󰂂" "󰁹"]
                        (min 10 (/ (+ capacity 4) 10))))
                capacity)))))

(defun emanix/modeline--poll-volume ()
  "Refresh `emanix/modeline--volume' asynchronously, then render.
Asynchronous because a wedged pipewire would otherwise stall the compositor."
  (when (and (executable-find "wpctl")
             (not (get-process "emanix-modeline-wpctl")))
    (make-process
     :name "emanix-modeline-wpctl"
     :command '("wpctl" "get-volume" "@DEFAULT_AUDIO_SINK@")
     :noquery t
     :filter (lambda (_proc out)
               (setq emanix/modeline--volume
                     (when (string-match "Volume: \\([0-9.]+\\)\\(.*\\[MUTED\\]\\)?" out)
                       (if (match-string 2 out)
                           "mute"
                         (round (* 100 (string-to-number (match-string 1 out)))))))
               (emanix/modeline--render)))))

(defun emanix/modeline--volume-segment ()
  "Return the rendered volume segment, if any."
  (when-let* ((v emanix/modeline--volume))
    (if (equal v "mute")
        "󰖁"
      (format "%s %s%%" (cond ((< v 34) "󰕿") ((< v 67) "󰖀") (t "󰕾")) v))))

(defun emanix/modeline--extra-segments ()
  "Call each of `emanix/modeline-extra-segments'; a signalling one yields nil."
  (mapcar (lambda (f)
            (condition-case err
                (funcall f)
              (error
               (message "emanix/modeline: segment %S failed: %S" f err)
               nil)))
          emanix/modeline-extra-segments))

(defun emanix/modeline--render ()
  "Compose the status string and mark the tab bar for repaint.
The repaint is unconditional: the slot list in the same bar has no other
reliable refresh.  See `emanix/ewm-tab-bar-slots'."
  (setq emanix/modeline-status
        (mapconcat
         #'identity
         (delq nil
               (append
                (list emanix/modeline--wifi-status
                      (let ((cpu (emanix/modeline--cpu)))
                        (when (> cpu emanix/modeline-threshold)
                          (format "cpu %d%%" cpu)))
                      (when-let* ((r (emanix/modeline--ram)))
                        (when (> r emanix/modeline-threshold)
                          (format "ram %d%%" r)))
                      (when-let* ((g (emanix/modeline--gpu)))
                        (when (> g emanix/modeline-threshold)
                          (format "gpu %d%%" g))))
                (emanix/modeline--extra-segments)
                (list (emanix/modeline--volume-segment)
                      (emanix/modeline--battery)
                      (emanix/modeline--clock))))
         "   "))
  (force-mode-line-update t))

(defun emanix/modeline--wifi-segment (operstate)
  "Wifi segment for a sysfs OPERSTATE string: a marker unless it is \"up\"."
  (unless (equal "up" (string-trim operstate)) "wifi✗"))

(defun emanix/modeline--update ()
  "Render-cadence refresh: sysfs and procfs only, never a subprocess."
  (let ((file (and emanix/modeline--wifi-dev
                   (format "/sys/class/net/%s/operstate" emanix/modeline--wifi-dev))))
    (setq emanix/modeline--wifi-status
          (when (and file (file-readable-p file))
            (emanix/modeline--wifi-segment
             (with-temp-buffer
               (insert-file-contents file)
               (buffer-string))))))
  (emanix/modeline--render))

(defun emanix/tab-bar-status ()
  "Right-aligned `tab-bar-format' item showing `emanix/modeline-status'."
  `((global menu-item
            ,(if (equal emanix/modeline-status "")
                 " "
               (concat emanix/modeline-status "  "))
            ignore)))

;;;###autoload
(define-minor-mode emanix/modeline-mode
  "Refresh `emanix/modeline-status' on a timer, and volume on a slower one."
  :global t
  (when emanix/modeline--timer (cancel-timer emanix/modeline--timer))
  (when emanix/modeline--probe-timer (cancel-timer emanix/modeline--probe-timer))
  (setq emanix/modeline--timer nil
        emanix/modeline--probe-timer nil)
  (when emanix/modeline-mode
    ;; Hardware paths are found once here, not on every tick.
    (setq emanix/modeline--prev-cpu nil
          emanix/modeline--gpu-file
          (car (file-expand-wildcards
                "/sys/class/drm/card*/device/gpu_busy_percent"))
          emanix/modeline--battery-dir
          (car (file-expand-wildcards "/sys/class/power_supply/BAT*"))
          emanix/modeline--wifi-dev
          (seq-find
           (lambda (d) (file-exists-p (format "/sys/class/net/%s/wireless" d)))
           (and (file-directory-p "/sys/class/net")
                (directory-files "/sys/class/net" nil "^[^.]")))
          emanix/modeline--timer
          (run-at-time 0 emanix/modeline-interval #'emanix/modeline--update)
          emanix/modeline--probe-timer
          (run-at-time 0 emanix/modeline-probe-interval
                       #'emanix/modeline--poll-volume))))

(provide 'emanix-modeline)
;;; emanix-modeline.el ends here
