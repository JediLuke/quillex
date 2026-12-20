;; sample_lfe.lfe — Lisp Flavoured Erlang
;;
;; HEADS UP: Makeup has NO lexer registered for the .lfe extension, so
;; this file will open in Quillex with NO syntax highlighting at all.
;; That is not a bug in the file — it is a genuine gap in the lexer
;; catalogue. Open sample_lfe_as.lisp for the identical code under a
;; .lisp extension, which syntect's Lisp grammar does highlight.
;;
;; Folding still works here, because folding is indentation-based and
;; owes nothing to the lexer. Nice illustration that the two features
;; are independent.

(defmodule sample-lfe
  (behaviour gen_server)
  (export (start_link 0)
          (stop 0)
          (push 1)
          (drain 0))
  (export (init 1)
          (handle_call 3)
          (handle_cast 2)
          (handle_info 2)
          (terminate 2)))

(defrecord state
  (queue '())
  (dropped 0)
  (timer 'undefined))

(defun MAX-QUEUE () 1024)
(defun FLUSH-INTERVAL () 5000)
(defun GOLDEN-RATIO () 1.6180339887)

;;; ------------------------------------------------------------------
;;; API
;;; ------------------------------------------------------------------

(defun start_link ()
  (gen_server:start_link (tuple 'local 'sample-lfe) 'sample-lfe '() '()))

(defun stop ()
  (gen_server:stop 'sample-lfe))

(defun push (item)
  (gen_server:cast 'sample-lfe (tuple 'push item)))

(defun drain ()
  (gen_server:call 'sample-lfe 'drain 10000))

;;; ------------------------------------------------------------------
;;; gen_server callbacks
;;; ------------------------------------------------------------------

(defun init (_args)
  (erlang:process_flag 'trap_exit 'true)
  (let ((timer (erlang:send_after (FLUSH-INTERVAL) (self) 'flush)))
    (tuple 'ok (make-state timer timer))))

(defun handle_call
  (('drain _from st)
   (tuple 'reply (lists:reverse (state-queue st)) (set-state-queue st '())))
  ((request _from st)
   (tuple 'reply (tuple 'error (tuple 'unknown_request request)) st)))

(defun handle_cast
  (((tuple 'push item) st)
   (let ((queue (state-queue st)))
     (if (>= (length queue) (MAX-QUEUE))
       (tuple 'noreply (set-state-dropped st (+ 1 (state-dropped st))))
       (tuple 'noreply (set-state-queue st (cons item queue))))))
  ((_msg st)
   (tuple 'noreply st)))

(defun handle_info
  (('flush st)
   (erlang:cancel_timer (state-timer st))
   (flush-queue (lists:reverse (state-queue st)))
   (let ((timer (erlang:send_after (FLUSH-INTERVAL) (self) 'flush)))
     (tuple 'noreply (set-state-queue (set-state-timer st timer) '()))))
  ((_info st)
   (tuple 'noreply st)))

(defun terminate (_reason st)
  (flush-queue (lists:reverse (state-queue st)))
  'ok)

;;; ------------------------------------------------------------------
;;; Internal
;;; ------------------------------------------------------------------

(defun flush-queue
  (('()) 'ok)
  ((items)
   (lists:foreach
     (lambda (item)
       (case (classify item)
         ((tuple 'ok value)
          (io:format "ok: ~p~n" (list value)))
         ((tuple 'error reason)
          (io:format "dropped ~p because ~p~n" (list item reason)))))
     items)
   'ok))

(defun classify
  ((item) (when (is_integer item) (> item 0))
   (tuple 'ok (* item 2)))
  ((item) (when (is_binary item))
   (let ((size (byte_size item)))
     (cond ((=:= size 0)   (tuple 'error 'empty))
           ((> size 255)   (tuple 'error 'too_long))
           ('true          (tuple 'ok item)))))
  (((tuple 'pair a b))
   (tuple 'ok (tuple a b)))
  ((_other)
   (tuple 'error 'unsupported)))

(defun squares (n)
  (lc ((<- x (lists:seq 1 n))
       (=:= 1 (rem x 2)))
    (* x x)))

(defun total (n)
  (lists:foldl (lambda (x acc) (+ x acc)) 0 (squares n)))
