;;;; sample_lisp.lisp
;;;;
;;;; Common Lisp, for exercising Quillex highlighting and folding.
;;;; Syntect's "Lisp" grammar handles .lisp, .cl, .el and .scm.
;;;;
;;;; Lisp is the interesting folding case: folds here are indentation
;;;; folds, not paren folds, so a well-formatted file folds cleanly and
;;;; a badly formatted one does not fold at all. Worth seeing.

(defpackage :quillex-sample
  (:use :common-lisp)
  (:export #:make-node
           #:node-walk
           #:summarise
           #:+golden-ratio+))

(in-package :quillex-sample)

(defconstant +golden-ratio+ 1.6180339887498948d0)
(defconstant +max-depth+ 12)
(defparameter *verbose* nil
  "When true, every walk step prints a line.")

(defstruct (node (:constructor make-node (name &key (weight 0) (children nil))))
  (name "" :type string)
  (weight 0 :type number)
  (children nil :type list))

(defun node-walk (node visitor &optional (depth 0))
  "Depth-first walk, calling VISITOR with DEPTH and NODE."
  (when (and node (< depth +max-depth+))
    (funcall visitor depth node)
    (dolist (child (node-children node))
      (node-walk child visitor (1+ depth)))))

(defun total-weight (node)
  (let ((total 0))
    (node-walk node
               (lambda (depth child)
                 (declare (ignore depth))
                 (incf total (node-weight child))))
    total))

(defun summarise (root)
  "Render ROOT as an indented table of strings."
  (let ((rows '()))
    (node-walk root
               (lambda (depth node)
                 (let* ((indent (make-string (* 2 depth) :initial-element #\Space))
                        (scaled (* (node-weight node) +golden-ratio+))
                        (line (format nil "~a~12a ~10,4f" indent (node-name node) scaled)))
                   (when *verbose*
                     (format t "visiting ~a at depth ~d~%" (node-name node) depth))
                   (push line rows))))
    (nreverse rows)))

(defun classify (item)
  "A cond with several branches, because cond folds nicely."
  (cond
    ((null item)
     (values :empty nil))
    ((integerp item)
     (if (plusp item)
         (values :positive (* item 2))
         (values :non-positive item)))
    ((stringp item)
     (let ((len (length item)))
       (cond
         ((zerop len) (values :empty nil))
         ((> len 255) (values :too-long len))
         (t (values :string item)))))
    ((consp item)
     (values :list (length item)))
    (t
     (values :unsupported item))))

(defmacro with-timing ((label) &body body)
  "Time BODY and report against LABEL."
  (let ((start (gensym "START"))
        (result (gensym "RESULT")))
    `(let ((,start (get-internal-real-time)))
       (let ((,result (progn ,@body)))
         (format t "~a took ~,3f seconds~%"
                 ,label
                 (/ (- (get-internal-real-time) ,start)
                    internal-time-units-per-second))
         ,result))))

(defun demo ()
  (let* ((leaf-a (make-node "leaf-a" :weight 3))
         (leaf-b (make-node "leaf-b" :weight 4))
         (branch (make-node "branch" :weight 2 :children (list leaf-a leaf-b)))
         (root   (make-node "root"   :weight 1 :children (list branch))))
    (with-timing ("summarise")
      (dolist (line (summarise root))
        (format t "~a~%" line)))
    (format t "total weight: ~,3f~%" (total-weight root))
    (multiple-value-bind (kind value) (classify "a string")
      (format t "classified as ~a -> ~a~%" kind value))
    root))
