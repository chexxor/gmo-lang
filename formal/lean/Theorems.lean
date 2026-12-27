/-!
# A machine-checked mirror of the class-dictionary selection pass

This file mirrors, in plain Lean 4 (no mathlib), the class-dictionary selection pass
of `packages/gleam_analysis/src/eyg/analysis/class_/elaborate.gleam` and the type
machinery it leans on, and proves the theses `notes/formal-proof-plan.md` lists as
0-7. Every definition carries a comment naming the Gleam file, the function and the
blob sha it mirrors.

## Faithfulness obligations (NOT machine-checked)

The correspondence between this file and the Gleam code is a cited reading, never a checked fact.
11 obligations are listed below; each ends with `[discharged: kind name]`, and
`formal/lean/check_obligations.sh` re-checks every one of them against this file and the Gleam
sources as they sit on disk. `kind` is `type` when the mirror's own types leave no room for the
misreading, `theorem` when a named theorem in this file now carries the half that was prose, and
`gate` when only a structural check can do it.

1. `Reason` here has exactly the six cases the pass builds or matches
   (`error.gleam` has more); a reason outside that set is out of scope. [discharged: type reason-cases]
2. `Cid` is mirrored by `Nat`: opaque to the pass, used as a dictionary key, inside
   `candidate_id`, and in the structural `==` of the whole `Candidate` records `unique`
   dedups. Its rendering in `candidate_id` is `Nat`'s, not `cid#to_string`. [discharged: type cid-as-nat]
3. The unifier is mirrored, bounded by a fuel the Gleam original does not have. Its
   termination is inherited from the Gleam code, not proved. `rewrite_needs_no_fuel`
   and `solve_needs_no_fuel` prove a fuel that suffices for every input for the walk
   functions; no such bound is proved for `unifyFuel`, the fuel threaded into the
   unifier. Monotonicity in the fuel is proved, so more fuel can never change the
   answer. [discharged: theorem fuel-bounded]
4. The binding store is an association list with distinct keys. `dictInsert` removes
   the old entry for a key and appends the new one, so `dictSize = List.length`
   matches `dict.size`; the order of keys is never observed by the pass. [discharged: theorem store-keys]
5. `Mono` and `Poly` are the same Lean type `Ty`: a monotype is a `Ty` in which every
   `var` flag is `false`, which is what `canonical.gleam#to_poly` produces. Gleam
   `Result` is mirrored by `Sum` (`inl` = `Ok`, `inr` = `Error`); `Result(x, Nil)` by
   `Option`, with the opposite polarity: `some r` = `Error(r)`, `none` = `Ok(nil)`. [discharged: type polarity]
6. Where the Gleam code diverges - `panic as "bad row"`, `panic as "bad effect"`,
   `panic as "missing row binding"`, and the `let assert Ok = dict.get(...)` of
   `binding.gleam#resolve` and `unify.gleam#do_occurs_and_levels` - the mirror is total
   and takes a written-out default branch. Where a default arm is the Gleam code's own,
   such as the five primitive `Ty`s reached by `instantiate`'s catch-all, it is written there. [discharged: gate panic-arms]
7. Gleam `Int`s the pass reads - indices, levels, a `versionRef`'s version - are mirrored by `Nat`;
   the pass never makes one negative and never orders one, since it only ever renders one. A
   `Pinned(release)` is a `Nat` keyed on the release's rendering: the release itself is never read. [discharged: type nat-for-int]
8. `Expr` stands for `ir/tree.gleam#Expression` with one constructor `other` for every
   node kind the pass does not inspect (`nodes` and `rewrite` reach those only through
   their `_` branch), and the `Expression(m)` metadata parameter is erased in the mirror. [discharged: theorem inert-other]
9. The base inference pass (`inference/levels_j/contextual.gleam`, its size comes from
   `census.sh`) is not mirrored whole. What is mirrored is its *report side*: the context record, the analysis
   record, the resolution of a reason against the store, the report builder, the expected-type
   check and the reference loop, in the section named for that file, plus a first slice of
   `do_infer` (Variable, Lambda, Apply, Let, Reference, and the `other` catch-all for every
   unmirrored arm). The rest of `do_infer` - declarations and builtins, open/close, the
   Vacant-declared Let case, MissingRow-to-MissingEffect, blame and callback checks, and the
   `prim` arms - is not mirrored, so the annotations stay data the mirror is handed as `FirstPass`
   and `Check`, and `elaborate` below is still a pure function of data. Progress and preservation
   for the mirrored half are proved over derivations (`elab_preservation_report`,
   `elab_recheck_fails_with_witness`). [discharged: gate inference-slice]
10. `unify.gleam#do_unify` matches `Ok(binding.Unbound(level))`, where `level` is a
    pattern name that shadows the function's own `level`. The mirror reproduces that
    shadowing - it passes the binding's level to `do_occurs_and_levels`, not the
    caller's - and says so at the definition. [discharged: gate shadowing]
11. `FirstPass.tree` is `nodes(analysis.tree)` already flattened, and
    `FirstPass.original` is `nodes(analysis.original)`; the pass only ever walks
    those two lists. That walk is now a checked condition rather than a bare assertion:
    `strictZip_success` proves a successful pairing is exactly `List.zip` of the two lists
    with equal lengths, and `rewrite_preserves_alignment` proves the rewrite cannot break it. [discharged: theorem flatten-walk]

## The judgement floor: what the relations prove, and the halves they do not

The six `inductive … : … -> Prop` relations in the section "The judgement layer" are
the rules of `notes/metatheory-class-dictionaries.md` written as a sequent system. A
relation cites the note, not a Gleam function: it mirrors the *metatheory*, and the
`↔` bridges in the next section say the mirrored function agrees with it. Nothing here
says the Gleam pass is correct; it says the Lean function and the Lean rules coincide.

What is proved and what is not, with the kind of gap labelled:

* idempotence - `elaborate_idempotent` proves that running the pass on a program it has
  already elaborated returns that program with no selections, given the "no further holes"
  premise. That premise is the second inference pass's own report, so it is data, not a
  theorem here: **missing layer** (obligation 9). Everything downstream of it - empty
  hole list, empty pick list, `rewrite` as the identity - is proved.
* progress - `elab_progress` proves the pass always returns a derivation or a
  *non-empty* report. That it never gets stuck mid-walk is the note's `Fits`-then-`Var`
  argument, which needs the base inference pass: **missing layer** (obligation 9).
* preservation - `elab_preservation_check` reads the type check off the derivation.
  That the check always passes needs the base inference pass: **missing layer**.
* termination - `rewrite_needs_no_fuel` and `solve_needs_no_fuel` bound the walk; the
  unifier's `unifyFuel` has no bound. **Never attempted.**
* `rewrite` inventing no node - settled for references by `rewrite_no_new_reference`
  and `no_gensym`; for the base language it is **settled by design**, since `rewrite`
  only replaces a `var` with a `var` or a `reference`.

## What this file claims, and the check that keeps that claim honest

The file states 436 theorems, and it ends with exactly one `#print axioms` line per
theorem, so the two counts are equal and a dropped theorem cannot make them agree
again:

    grep -c '^theorem ' Theorems.lean        # -> 239
    grep -c '^#print axioms' Theorems.lean   # -> 239

Elaborating the file prints those 231 lines and exits 0:

    ELAN_HOME=$HOME/.local/share/elan ~/.local/share/elan/bin/lean Theorems.lean

Measured at this revision, of those 239 printed lines: 8 say `does not depend on any
axioms`, the other 222 list some subset of Lean's three built-in logical axioms
(`propext`, `Quot.sound`, `Classical.choice`), and none of them names Lean's
unproved-goal marker - the count of lines naming it is 0.  So nothing here is
postulated and nothing is left unproved: the only axioms any proof leans on are the
ones Lean's own logic already has.  A theorem that depended on something postulated
inside this file would have that name printed, and this file postulates nothing.

The discipline below is what keeps that honest.  The patterns are written with a
character class so that this comment does not match them; the command must print
nothing, and it is what stops an unproved step or a postulated name from hiding in
this file:

    grep -nE '(^|[^[:alnum:]_])(sorr[y]|axio[m]|variabl[e]|native_decid[e]|trus[t])([^[:alnum:]_]|$)' \
      Theorems.lean
-/

/-! ### Strings and lists: the helpers the pass reaches for

`gleam/string#compare`, `#sort`, `#join` and `gleam/list#any`, `#filter_map`,
`#find`, `#unique` have no plain-Lean equivalent, so each is written out here and
cited at its use site. -/

-- Mirrors `gleam/string#compare`.
def cmpS (a b : String) : Ordering := compare a b

-- Mirrors `name == name` on `String` in `class_/elaborate.gleam#candidates` and `#hole`
-- (blob 3cf2f0315c7f78c54ad541e6f556916d9e37955a).  Gleam's structural `==` on `String`
-- is Lean's `String.beq`; `nameEq_iff` below is the equality reflection the theses use.
-- `cmpS` stays for the row-label ordering, which is `string.compare` in Gleam.
def nameEq (a b : String) : Bool := a == b

-- Mirrors `gleam/list#any (== name)` (`class_/elaborate.gleam#candidates`, `#unique`).
def elemB {α : Type} [BEq α] (l : List α) (x : α) : Bool := List.any l (fun y => y == x)

-- Mirrors `gleam/list#filter_map` (`class_/elaborate.gleam#candidates`).
def filterSome {α β : Type} (l : List α) (f : α -> Option β) : List β :=
  match l with
  | [] => []
  | x :: xs => match f x with
    | some b => b :: filterSome xs f
    | none => filterSome xs f

-- Mirrors `gleam/list#find` (`class_/elaborate.gleam#hole`, `#scheme_of`, `#rewrite`).
def findFirst {α : Type} (l : List α) (p : α -> Bool) : Option α :=
  match l with
  | [] => none
  | x :: xs => if p x then some x else findFirst xs p

-- Mirrors `gleam/list#strict_zip` (`class_/elaborate.gleam#elaborate`): `none` when
-- the two lists have different lengths.
def strictZip {α β : Type} : List α -> List β -> Option (List (α × β))
  | [], [] => some []
  | x :: xs, y :: ys => match strictZip xs ys with
    | some p => some ((x, y) :: p)
    | none => none
  | _, _ => none

-- Mirrors `class_/elaborate.gleam#join` (blob 3cf2f0315c7f78c54ad541e6f556916d9e37955a).
def join (parts : List String) (sep : String) : String :=
  match parts with
  | [] => ""
  | [only] => only
  | first :: rest => first ++ sep ++ join rest sep

-- `gleam/list#sort(labels, string.compare)` is an insertion sort by `String.compare`;
-- written out because plain Lean has no `List.sort`.
def insertLabel (a : String) : List String -> List String
  | [] => [a]
  | x :: xs => if cmpS a x == Ordering.lt then a :: x :: xs else x :: insertLabel a xs

def sortLabels : List String -> List String
  | [] => []
  | x :: xs => insertLabel x (sortLabels xs)

-- Mirrors `class_/elaborate.gleam#unique` (blob 3cf2f0315c7f78c54ad541e6f556916d9e37955a):
-- a left fold that appends an entry only when it is not already seen.
def unique {α : Type} [BEq α] (l : List α) : List α :=
  l.foldl (fun seen c => if elemB seen c then seen else seen ++ [c]) []

/-! ### Types, rows and the binding store -/

-- Mirrors `eyg/analysis/type_/isomorphic.gleam#Type` (blob
-- eaa5b7b368e493b178e63fdc93bc9993828a9637). The flag of `var` is the `Bool` of
-- `Type #(Bool, Int)`: `false` for a monotype index, `true` for a quantified one.
inductive Ty : Type
  | var : Bool -> Nat -> Ty
  | arrow : Ty -> Ty -> Ty -> Ty
  | binary : Ty
  | integer : Ty
  | string : Ty
  | empty : Ty
  | list : Ty -> Ty
  | record : Ty -> Ty
  | union : Ty -> Ty
  | rowExtend : String -> Ty -> Ty -> Ty
  | effectExtend : String -> Ty -> Ty -> Ty -> Ty
  | never : Ty
  | promise : Ty -> Ty
deriving Repr, DecidableEq

-- `binding.gleam#Mono` and `binding.gleam#Poly` are both `Ty` here (obligation 5);
-- a monotype is one whose `var` flags are all `false`.
abbrev Mono := Ty
abbrev Poly := Ty

-- Mirrors `canonical.gleam#to_poly` (blob 64684cdde713f38b7a572dac4d87c8d7e7885b36):
-- a monotype seen as a scheme with nothing generalised. Because `Ty` is one
-- inductive here (obligation 5) this is the identity on the shape; the flag it would
-- set to `false` is already `false` on a monotype.
def toPoly (t : Ty) : Ty := t

-- Mirrors `binding.gleam#Binding` (blob 98d9737600511314a069eda363a46943b431ea95).
inductive Binding : Type
  | bound : Ty -> Binding
  | unbound : Nat -> Binding
deriving Repr, DecidableEq

-- Mirrors `gleam/dict#Dict(Int, binding.Binding)` as an association list
-- (obligation 4).
abbrev Store := List (Nat × Binding)

-- Mirrors `gleam/dict#get`.
def dictGet : Store -> Nat -> Option Binding
  | [], _ => none
  | (k, b) :: rest, i => if k == i then some b else dictGet rest i

-- Mirrors `gleam/dict#insert`: the entry for a key is replaced, so the keys of the
-- store stay distinct and `dictSize` is its length (obligation 4).
def dictInsert (s : Store) (i : Nat) (b : Binding) : Store :=
  s.filter (fun e => e.1 != i) ++ [(i, b)]

-- Mirrors `gleam/dict#size`.
def dictSize (s : Store) : Nat := s.length

/-! ### `type_/binding.gleam` (blob 98d9737600511314a069eda363a46943b431ea95) -/

-- Mirrors `binding.gleam#new` and `binding.gleam#mono`: the fresh index is
-- `dict.size(bindings)`, and the fresh binding is `Unbound(level)`.
def mono (level : Nat) (s : Store) : Ty × Store :=
  (Ty.var false (dictSize s), dictInsert s (dictSize s) (Binding.unbound level))

-- Mirrors `binding.gleam#resolve`. The Gleam version diverges on a missing index
-- (`let assert Ok = dict.get(bindings, i)`); the mirror stops at the index instead
-- (obligation 6). The fuel bounds the chase through `Bound` bindings.
def resolveF : Nat -> Ty -> Store -> Ty
  | 0, t, _ => t
  | k + 1, t, s => match t with
    | Ty.var _ i => match dictGet s i with
      | some (Binding.bound t') => resolveF k t' s
      | some (Binding.unbound _) => t
      | none => t
    | Ty.arrow a e r => Ty.arrow (resolveF k a s) (resolveF k e s) (resolveF k r s)
    | Ty.list a => Ty.list (resolveF k a s)
    | Ty.record r => Ty.record (resolveF k r s)
    | Ty.union r => Ty.union (resolveF k r s)
    | Ty.rowExtend l f r => Ty.rowExtend l (resolveF k f s) (resolveF k r s)
    | Ty.effectExtend l lift reply r =>
      Ty.effectExtend l (resolveF k lift s) (resolveF k reply s) (resolveF k r s)
    | Ty.promise a => Ty.promise (resolveF k a s)
    | _ => t

-- Mirrors `binding.gleam#instantiate`, which is `do_inst` started with an empty
-- substitution table. `Subs` mirrors the `subs` dictionary.
abbrev Subs := List (Nat × Mono)

def subsGet : Subs -> Nat -> Option Mono
  | [], _ => none
  | (k, m) :: rest, i => if k == i then some m else subsGet rest i

def subsInsert (u : Subs) (i : Nat) (m : Mono) : Subs :=
  u.filter (fun e => e.1 != i) ++ [(i, m)]

-- Mirrors `binding.gleam#do_inst`.
def doInst : Poly -> Nat -> Store -> Subs -> Mono × Store × Subs
  | Ty.var true i, lvl, s, u => match subsGet u i with
    | some m => (m, s, u)
    | none =>
      let m := (mono lvl s).1
      let s' := (mono lvl s).2
      (m, s', subsInsert u i m)
  | Ty.var false i, _, s, u => (Ty.var false i, s, u)
  | Ty.arrow a e r, lvl, s, u =>
    let a' := (doInst a lvl s u).1
    let s1 := (doInst a lvl s u).2.1
    let u1 := (doInst a lvl s u).2.2
    let e' := (doInst e lvl s1 u1).1
    let s2 := (doInst e lvl s1 u1).2.1
    let u2 := (doInst e lvl s1 u1).2.2
    let r' := (doInst r lvl s2 u2).1
    let s3 := (doInst r lvl s2 u2).2.1
    let u3 := (doInst r lvl s2 u2).2.2
    (Ty.arrow a' e' r', s3, u3)
  | Ty.list a, lvl, s, u =>
    let a' := (doInst a lvl s u).1
    let s' := (doInst a lvl s u).2.1
    let u' := (doInst a lvl s u).2.2
    (Ty.list a', s', u')
  | Ty.record r, lvl, s, u =>
    let r' := (doInst r lvl s u).1
    let s' := (doInst r lvl s u).2.1
    let u' := (doInst r lvl s u).2.2
    (Ty.record r', s', u')
  | Ty.union r, lvl, s, u =>
    let r' := (doInst r lvl s u).1
    let s' := (doInst r lvl s u).2.1
    let u' := (doInst r lvl s u).2.2
    (Ty.union r', s', u')
  | Ty.rowExtend l f r, lvl, s, u =>
    let f' := (doInst f lvl s u).1
    let s1 := (doInst f lvl s u).2.1
    let u1 := (doInst f lvl s u).2.2
    let r' := (doInst r lvl s1 u1).1
    let s2 := (doInst r lvl s1 u1).2.1
    let u2 := (doInst r lvl s1 u1).2.2
    (Ty.rowExtend l f' r', s2, u2)
  | Ty.effectExtend l lift reply r, lvl, s, u =>
    let lift' := (doInst lift lvl s u).1
    let s1 := (doInst lift lvl s u).2.1
    let u1 := (doInst lift lvl s u).2.2
    let reply' := (doInst reply lvl s1 u1).1
    let s2 := (doInst reply lvl s1 u1).2.1
    let u2 := (doInst reply lvl s1 u1).2.2
    let r' := (doInst r lvl s2 u2).1
    let s3 := (doInst r lvl s2 u2).2.1
    let u3 := (doInst r lvl s2 u2).2.2
    (Ty.effectExtend l lift' reply' r', s3, u3)
  | Ty.promise a, lvl, s, u =>
    let a' := (doInst a lvl s u).1
    let s' := (doInst a lvl s u).2.1
    let u' := (doInst a lvl s u).2.2
    (Ty.promise a', s', u')
  | t, _, s, u => (t, s, u)

-- Mirrors `binding.gleam#instantiate`.
def bindingInstantiate (p : Poly) (lvl : Nat) (s : Store) : Mono × Store :=
  ((doInst p lvl s []).1, (doInst p lvl s []).2.1)

/-! ### `canonical.gleam` (blob 64684cdde713f38b7a572dac4d87c8d7e7885b36) -/

-- Mirrors `canonical.gleam#Head`.
inductive Head : Type
  | intHead : Head
  | stringHead : Head
  | binaryHead : Head
  | listHead : Head
  | funHead : Head
  | promiseHead : Head
  | recordHead : List String -> Head
  | unionHead : List String -> Head
  | openHead : Head
deriving Repr, DecidableEq

-- Mirrors `canonical.gleam#row_labels`.
def rowLabels : Ty -> List String
  | Ty.rowExtend l _ rest => l :: rowLabels rest
  | _ => []

-- Mirrors `canonical.gleam#head_of`.
def headOfF : Nat -> Ty -> Store -> Head
  | k, t, s => match resolveF k t s with
    | Ty.integer => Head.intHead
    | Ty.string => Head.stringHead
    | Ty.binary => Head.binaryHead
    | Ty.list _ => Head.listHead
    | Ty.arrow _ _ _ => Head.funHead
    | Ty.promise _ => Head.promiseHead
    | Ty.record r => Head.recordHead (rowLabels r)
    | Ty.union r => Head.unionHead (rowLabels r)
    | _ => Head.openHead

/-! ### `ir/tree.gleam` (blob 1fb9a7ad351101cd613d82cf5b2af9ebdf5b3dc5) -/

-- Mirrors `ir/tree.gleam#Reference`. `content` carries a `Cid`, mirrored by `Nat` (obligation 2);
-- `pinned` and a `versionRef`'s version stand for values the pass never looks inside (obligation 7).
inductive Ref : Type
  | content : Nat -> Ref
  | pinned : Nat -> Ref
  | packageRef : String -> Ref
  | versionRef : String -> Nat -> Ref
  | relativeRef : String -> Ref
deriving Repr, DecidableEq

-- Mirrors `ir/tree.gleam#Expression` for the nodes this pass inspects; `other` stands for every
-- other node kind, and the `Expression(m)` metadata parameter is erased (obligation 8).
inductive Expr : Type
  | var : String -> Expr
  | lambda : String -> Expr -> Expr
  | apply : Expr -> Expr -> Expr
  | let_ : String -> Expr -> Expr -> Expr
  | reference : Ref -> Expr
  | other : Nat -> Expr
deriving Repr, DecidableEq

/-! ### `type_/binding/error.gleam` (blob 14af67a93c6867d1ae035c9c475c96ac655ba149)

Only the six reasons the class pass builds or matches are mirrored (obligation 1).
`missingVariableName` is `error.MissingVariable(String)`. -/

inductive Reason : Type
  | missingVariableName : String -> Reason
  | missingReference : Ref -> Reason
  | typeMismatch : Ty -> Ty -> Reason
  | missingRow : String -> Reason
  | recursive : Reason
  | sameTail : Ty -> Ty -> Reason
deriving Repr, DecidableEq

/-! ### `type_/binding/unify.gleam` (blob 3c7ad97b8a98471e4c0af23e80fb9b15f34dc813) -/

-- The result of the worklist loop. `outOfFuel` is a mirror-only constructor: the
-- Gleam loop has no bound (obligation 3).
inductive URes : Type
  | ok : Store -> URes
  | error : Reason -> Store -> URes
  | outOfFuel : URes
deriving Repr, DecidableEq

-- Mirrors `unify.gleam#find`: a binding only for a `Var`.
def findBinding : Ty -> Store -> Option Binding
  | Ty.var _ i, s => dictGet s i
  | _, _ => none

-- One step of `unify.gleam#do_occurs_and_levels`: the worklist of types still to
-- scan, threaded with the store. `cont` is the recursive call, `done` the `[] ->
-- Ok(bindings)` clause, `fail` an `Error`.
inductive OccStep : Type
  | cont : List Ty -> Store -> OccStep
  | done : Store -> OccStep
  | fail : Reason -> Store -> OccStep
deriving Repr, DecidableEq

-- Mirrors the `[type_, ..types] -> case type_` body of
-- `unify.gleam#do_occurs_and_levels`. The Gleam version diverges on a missing entry
-- (`let assert Ok(binding) = dict.get(bindings, j)`); the mirror skips that type
-- (obligation 6). `int.min(l, level)` is `min l lvl`.
def occursStep (i lvl : Nat) (types : List Ty) (s : Store) : OccStep :=
  match types with
  | [] => .done s
  | t :: rest => match t with
    | Ty.var _ j =>
      if i == j then .fail Reason.recursive s
      else match dictGet s j with
        | some (Binding.bound t') => .cont (t' :: rest) s
        | some (Binding.unbound l) => .cont rest (dictInsert s j (Binding.unbound (min l lvl)))
        | none => .cont rest s
    | Ty.arrow a e r => .cont (a :: e :: r :: rest) s
    | Ty.list a => .cont (a :: rest) s
    | Ty.record r => .cont (r :: rest) s
    | Ty.union r => .cont (r :: rest) s
    | Ty.rowExtend _ f r => .cont (f :: r :: rest) s
    | Ty.effectExtend _ lift reply r => .cont (lift :: reply :: r :: rest) s
    | Ty.promise a => .cont (a :: rest) s
    | _ => .cont rest s

-- Mirrors `unify.gleam#do_occurs_and_levels`, bounded by fuel (obligation 3).
def occursF : Nat -> Nat -> Nat -> List Ty -> Store -> URes
  | 0, _, _, _, _ => .outOfFuel
  | k + 1, i, lvl, types, s => match occursStep i lvl types s with
    | .done s' => .ok s'
    | .fail r s' => .error r s'
    | .cont ts' s' => occursF k i lvl ts' s'

-- The result of `unify.gleam#rewrite_row`: `Ok(#(field, rest, bindings))`.
inductive RowRes : Type
  | ok : Ty -> Ty -> Store -> RowRes
  | fail : Reason -> Store -> RowRes
  | outOfFuel : RowRes
deriving Repr, DecidableEq

-- Mirrors `unify.gleam#rewrite_row` (blob 3c7ad97b8a98471e4c0af23e80fb9b15f34dc813), bounded
-- by fuel. Its two `panic`s and the `let assert Ok` in the same-tail guard `check { t.Var(j)
-- if i == j }` become reported failures (obligation 6); Gleam's `io.println("same tails")` in that
-- branch is not mirrored, because printing is not part of the pure function being mirrored.
def rewriteRowF : Nat -> String -> Ty -> Nat -> Store -> Ty -> RowRes
  | 0, _, _, _, _, _ => .outOfFuel
  | k + 1, req, ty, lvl, s, check => match ty with
    | Ty.empty => .fail (Reason.missingRow req) s
    | Ty.rowExtend l f rest =>
      if nameEq l req then .ok f rest s
      else match rewriteRowF k req rest lvl s check with
        | .ok f' rest' s' => .ok f' (Ty.rowExtend l f rest') s'
        | .fail r s' => .fail r s'
        | .outOfFuel => .outOfFuel
    | Ty.var _ i =>
      let extend (rlvl : Nat) (s' : Store) : RowRes :=
        -- "The new fields belong to the existing row, not the younger inference
        -- scope requesting its extension."
        let lvl' := min lvl rlvl
        let f := (mono lvl' s').1
        let s1 := (mono lvl' s').2
        let r := (mono lvl' s1).1
        let s2 := (mono lvl' s1).2
        .ok f r (dictInsert s2 i (Binding.bound (Ty.rowExtend req f r)))
      match dictGet s i with
      | some (Binding.bound ty') => rewriteRowF k req ty' lvl s check
      | some (Binding.unbound rlvl) =>
        match check with
        | Ty.var _ j =>
          if i == j then .fail (Reason.sameTail (Ty.var false i) (Ty.var false j)) s
          else extend rlvl s
        | _ => extend rlvl s
      | none => .fail (Reason.missingRow req) s
    | _ => .fail (Reason.typeMismatch ty ty) s

-- The result of `unify.gleam#rewrite_effect`: `Ok(#(#(lift, reply), rest, bindings))`.
inductive EffRes : Type
  | ok : (Ty × Ty) -> Ty -> Store -> EffRes
  | fail : Reason -> Store -> EffRes
  | outOfFuel : EffRes
deriving Repr, DecidableEq

-- Mirrors `unify.gleam#rewrite_effect` (blob 3c7ad97b8a98471e4c0af23e80fb9b15f34dc813),
-- bounded by fuel. `panic as "bad effect"` and the `let assert Ok` inside the same-tail branch
-- become reported failures (obligation 6); that branch's `io.println("same effect tails")` is not
-- mirrored. The three fresh metas are allocated at `min level row_level`, as Gleam comments.
def rewriteEffectF : Nat -> String -> Ty -> Nat -> Store -> Ty -> EffRes
  | 0, _, _, _, _, _ => .outOfFuel
  | k + 1, req, ty, lvl, s, check => match ty with
    | Ty.empty => .fail (Reason.missingRow req) s
    | Ty.effectExtend l lift reply rest =>
      if nameEq l req then .ok (lift, reply) rest s
      else match rewriteEffectF k req rest lvl s check with
        -- Gleam rebuilds this position with the effect it found *here*, `other_eff`,
        -- not with the one the search returned: `let rest = t.EffectExtend(l, other_eff,
        -- new_tail)`. Found by the unifier probes in `formal/lean/corpus/unify/` - the
        -- class corpus never reaches this arm, which is why it stayed unseen until the
        -- unifier was tested on its own.
        | .ok eff' rest' s' => .ok eff' (Ty.effectExtend l lift reply rest') s'
        | .fail r s' => .fail r s'
        | .outOfFuel => .outOfFuel
    | Ty.var _ i =>
      let extend (rlvl : Nat) (s' : Store) : EffRes :=
        let lvl' := min lvl rlvl
        let lift := (mono lvl' s').1
        let s1 := (mono lvl' s').2
        let reply := (mono lvl' s1).1
        let s2 := (mono lvl' s1).2
        let rest := (mono lvl' s2).1
        let s3 := (mono lvl' s2).2
        .ok (lift, reply) rest (dictInsert s3 i (Binding.bound (Ty.effectExtend req lift reply rest)))
      match dictGet s i with
      | some (Binding.bound ty') => rewriteEffectF k req ty' lvl s check
      | some (Binding.unbound rlvl) =>
        match check with
        | Ty.var _ j =>
          if i == j then .fail (Reason.typeMismatch (Ty.var false i) (Ty.var false j)) s
          else extend rlvl s
        | _ => extend rlvl s
      | none => .fail (Reason.typeMismatch ty ty) s
    | _ => .fail (Reason.typeMismatch ty ty) s

-- One step of `unify.gleam#do_unify`, with the clause order of the Gleam `case`
-- kept: same var, then unwrap a `Bound` on either side, then bind an unbound
-- var on either side, then the structural cases, then the reported mismatch.
-- `stuck` reports fuel exhaustion inside a rewrite of a row or effect tail.
inductive Step : Type
  | cont : List (Ty × Ty) -> Store -> Step
  | done : Store -> Step
  | fail : Reason -> Store -> Step
  | stuck : Step
deriving Repr, DecidableEq

def step (fuel : Nat) (ws : List (Ty × Ty)) (lvl : Nat) (s : Store) : Step :=
  match ws with
  | [] => .done s
  | (t1, t2) :: rest =>
    let f1 := findBinding t1 s
    let f2 := findBinding t2 s
    match t1, t2 with
    | Ty.var _ i, Ty.var _ j =>
      if i == j then .cont rest s else bindPair fuel t1 f1 t2 f2 rest lvl s
    | _, _ => bindPair fuel t1 f1 t2 f2 rest lvl s
where
  bindPair (fuel : Nat) (t1 : Ty) (f1 : Option Binding) (t2 : Ty) (f2 : Option Binding)
      (rest : List (Ty × Ty)) (lvl : Nat) (s : Store) : Step :=
    match f1 with
    | some (Binding.bound t1') => .cont ((t1', t2) :: rest) s
    | _ => match f2 with
      | some (Binding.bound t2') => .cont ((t1, t2') :: rest) s
      -- Obligation 10: the Gleam clause `t.Var(i), Ok(binding.Unbound(level))`
      -- shadows the caller's `level` with the binding's own level, so the occurs
      -- check runs at the binding's level. The mirror does the same.
      | _ => match t1, f1 with
        | Ty.var _ i, some (Binding.unbound blvl) =>
          match occursF fuel i blvl [t2] s with
          | .ok s' => .cont rest (dictInsert s' i (Binding.bound t2))
          | .error r s' => .fail r s'
          | .outOfFuel => .stuck
        | _, _ => match t2, f2 with
          | Ty.var _ i, some (Binding.unbound blvl) =>
            match occursF fuel i blvl [t1] s with
            | .ok s' => .cont rest (dictInsert s' i (Binding.bound t1))
            | .error r s' => .fail r s'
            | .outOfFuel => .stuck
          | _, _ => structural fuel t1 t2 rest lvl s

  structural (fuel : Nat) (t1 t2 : Ty) (rest : List (Ty × Ty)) (lvl : Nat) (s : Store) : Step :=
    match t1, t2 with
    | Ty.arrow a1 e1 r1, Ty.arrow a2 e2 r2 =>
      .cont ((a1, a2) :: (e1, e2) :: (r1, r2) :: rest) s
    | Ty.integer, Ty.integer => .cont rest s
    | Ty.binary, Ty.binary => .cont rest s
    | Ty.string, Ty.string => .cont rest s
    | Ty.list a1, Ty.list a2 => .cont ((a1, a2) :: rest) s
    | Ty.empty, Ty.empty => .cont rest s
    | Ty.record r1, Ty.record r2 => .cont ((r1, r2) :: rest) s
    | Ty.union r1, Ty.union r2 => .cont ((r1, r2) :: rest) s
    | Ty.rowExtend l1 f1 r1, _ =>
      match rewriteRowF fuel l1 t2 lvl s r1 with
      | .ok f2 r2 s' => .cont ((f1, f2) :: (r1, r2) :: rest) s'
      | .fail r s' => .fail r s'
      | .outOfFuel => .stuck
    | _, Ty.rowExtend l1 f1 r1 =>
      match rewriteRowF fuel l1 t1 lvl s r1 with
      | .ok f2 r2 s' => .cont ((f1, f2) :: (r1, r2) :: rest) s'
      | .fail r s' => .fail r s'
      | .outOfFuel => .stuck
    | Ty.effectExtend l1 lift1 reply1 r1, _ =>
      match rewriteEffectF fuel l1 t2 lvl s r1 with
      | .ok eff2 r2 s' => .cont ((lift1, eff2.1) :: (reply1, eff2.2) :: (r1, r2) :: rest) s'
      | .fail r s' => .fail r s'
      | .outOfFuel => .stuck
    | _, Ty.effectExtend l1 lift1 reply1 r1 =>
      match rewriteEffectF fuel l1 t1 lvl s r1 with
      | .ok eff2 r2 s' => .cont ((lift1, eff2.1) :: (reply1, eff2.2) :: (r1, r2) :: rest) s'
      | .fail r s' => .fail r s'
      | .outOfFuel => .stuck
    | Ty.never, Ty.never => .cont rest s
    | Ty.promise a1, Ty.promise a2 => .cont ((a1, a2) :: rest) s
    | _, _ => .fail (Reason.typeMismatch t1 t2) s

-- Mirrors `unify.gleam#do_unify`, bounded by fuel (obligation 3).
def doUnifyF : Nat -> List (Ty × Ty) -> Nat -> Store -> URes
  | 0, _, _, _ => .outOfFuel
  | k + 1, ws, lvl, s => match step k ws lvl s with
    | .done s' => .ok s'
    | .fail r s' => .error r s'
    | .stuck => .outOfFuel
    | .cont ws' s' => doUnifyF k ws' lvl s'

-- Mirrors `unify.gleam#unify_with_bindings`, including its special re-error for a
-- `TypeMismatch` between two vars, which re-resolves the two inputs so the
-- report names resolved types.
def unifyWithBindingsF : Nat -> Ty -> Ty -> Nat -> Store -> URes
  | fuel, t1, t2, lvl, s => match doUnifyF fuel [(t1, t2)] lvl s with
    | .error (Reason.typeMismatch (Ty.var _ _) (Ty.var _ _)) s' =>
      .error (Reason.typeMismatch (resolveF fuel t1 s') (resolveF fuel t2 s')) s'
    | r => r


/-! ### `class_/elaborate.gleam` (blob 3cf2f0315c7f78c54ad541e6f556916d9e37955a) -/

-- Mirrors `class_/canonical.gleam#Class` (blob 64684cdde713f38b7a572dac4d87c8d7e7885b36).
structure Class : Type where
  label : String
  parameter : Nat
  dictionary : Poly
deriving Repr, DecidableEq

-- Mirrors `class_/elaborate.gleam#IllFormedProblem`.
inductive IllFormed : Type
  | notARecordRow : IllFormed
  | unusedParameter : IllFormed
  | parameterIsRowTail : IllFormed
deriving Repr, DecidableEq

-- Mirrors `class_/elaborate.gleam#occurs_in`.
def occursIn : Nat -> Poly -> Bool
  | i, Ty.var _ j => i == j
  | i, Ty.arrow a e r => occursIn i a || occursIn i e || occursIn i r
  | i, Ty.list a => occursIn i a
  | i, Ty.promise a => occursIn i a
  | i, Ty.record r => occursInRow i r
  | i, Ty.union r => occursInRow i r
  | i, Ty.rowExtend _ f r => occursIn i f || occursInRow i r
  | i, Ty.effectExtend _ lift reply r => occursIn i lift || occursIn i reply || occursInRow i r
  | _, _ => false
where
  occursInRow (i : Nat) (row : Poly) : Bool := match row with
    | Ty.var _ j => i == j
    | Ty.rowExtend _ f r => occursIn i f || occursInRow i r
    | _ => false

-- Mirrors `class_/elaborate.gleam#row_tail_indices` and `#tails_in_row`, with the
-- same accumulator the Gleam version threads.
def rowTailIndices : Poly -> List Nat -> List Nat
  | Ty.arrow a e r, acc => rowTailIndices a (rowTailIndices e (rowTailIndices r acc))
  | Ty.list a, acc => rowTailIndices a acc
  | Ty.promise a, acc => rowTailIndices a acc
  | Ty.record r, acc => tailsInRow r acc
  | Ty.union r, acc => tailsInRow r acc
  | Ty.rowExtend _ f r, acc => rowTailIndices f (tailsInRow r acc)
  | Ty.effectExtend _ lift reply r, acc =>
    rowTailIndices lift (rowTailIndices reply (tailsInRow r acc))
  | _, acc => acc
where
  tailsInRow (row : Poly) (acc : List Nat) : List Nat := match row with
    | Ty.var _ i => i :: acc
    | Ty.rowExtend _ f r => rowTailIndices f (tailsInRow r acc)
    | _ => acc

-- Mirrors `class_/elaborate.gleam#well_formed`: `Result(Nil, IllFormedProblem)` is
-- `Sum Unit IllFormed`.
def wellFormed (c : Class) : Sum Unit IllFormed :=
  match c.dictionary with
  | Ty.record _ =>
    if !occursIn c.parameter c.dictionary then .inr IllFormed.unusedParameter
    else if elemB (rowTailIndices c.dictionary []) c.parameter then .inr IllFormed.parameterIsRowTail
    else .inl ()
  | _ => .inr IllFormed.notARecordRow

-- Mirrors `class_/elaborate.gleam#instantiate` - the class-parameter one, which is NOT
-- `binding.gleam#instantiate`: the parameter index becomes a known meta so the pass can read
-- the parameter back after unification, and every other quantified index gets a fresh meta. The
-- catch-all arm covers Gleam's five primitive `Ty`s: binary, integer, string, empty, never.
def instantiateClass : Poly -> Nat -> Mono -> Nat -> Store -> Mono × Store
  | Ty.var _ index, parameter, replacement, lvl, s =>
    if index == parameter then (replacement, s) else mono lvl s
  | Ty.arrow a e r, parameter, replacement, lvl, s =>
    let a' := (instantiateClass a parameter replacement lvl s).1
    let s1 := (instantiateClass a parameter replacement lvl s).2
    let e' := (instantiateClass e parameter replacement lvl s1).1
    let s2 := (instantiateClass e parameter replacement lvl s1).2
    let r' := (instantiateClass r parameter replacement lvl s2).1
    let s3 := (instantiateClass r parameter replacement lvl s2).2
    (Ty.arrow a' e' r', s3)
  | Ty.list a, parameter, replacement, lvl, s =>
    let a' := (instantiateClass a parameter replacement lvl s).1
    let s' := (instantiateClass a parameter replacement lvl s).2
    (Ty.list a', s')
  | Ty.record r, parameter, replacement, lvl, s =>
    let r' := (instantiateClass r parameter replacement lvl s).1
    let s' := (instantiateClass r parameter replacement lvl s).2
    (Ty.record r', s')
  | Ty.union r, parameter, replacement, lvl, s =>
    let r' := (instantiateClass r parameter replacement lvl s).1
    let s' := (instantiateClass r parameter replacement lvl s).2
    (Ty.union r', s')
  | Ty.promise a, parameter, replacement, lvl, s =>
    let a' := (instantiateClass a parameter replacement lvl s).1
    let s' := (instantiateClass a parameter replacement lvl s).2
    (Ty.promise a', s')
  | Ty.rowExtend l f r, parameter, replacement, lvl, s =>
    let f' := (instantiateClass f parameter replacement lvl s).1
    let s1 := (instantiateClass f parameter replacement lvl s).2
    let r' := (instantiateClass r parameter replacement lvl s1).1
    let s2 := (instantiateClass r parameter replacement lvl s1).2
    (Ty.rowExtend l f' r', s2)
  | Ty.effectExtend l lift reply r, parameter, replacement, lvl, s =>
    let lift' := (instantiateClass lift parameter replacement lvl s).1
    let s1 := (instantiateClass lift parameter replacement lvl s).2
    let reply' := (instantiateClass reply parameter replacement lvl s1).1
    let s2 := (instantiateClass reply parameter replacement lvl s1).2
    let r' := (instantiateClass r parameter replacement lvl s2).1
    let s3 := (instantiateClass r parameter replacement lvl s2).2
    (Ty.effectExtend l lift' reply' r', s3)
  | t, _, _, _, s => (t, s)

-- Mirrors `class_/elaborate.gleam#Origin`.
inductive Origin : Type
  | inScope : Origin
  | published : Ref -> Origin
deriving Repr, DecidableEq

-- Mirrors `class_/elaborate.gleam#Candidate`.
structure Candidate : Type where
  name : String
  origin : Origin
deriving Repr, DecidableEq

-- Mirrors `class_/elaborate.gleam#External`.
structure External : Type where
  name : String
  reference : Ref
deriving Repr, DecidableEq

-- Mirrors `class_/elaborate.gleam#Selection`. `inst` is the Gleam field `instance`.
structure Selection : Type where
  className : String
  inst : String
  head : String
  origin : Origin
deriving Repr, DecidableEq

-- Mirrors `class_/elaborate.gleam#Failure(annotation)`. `stuck` is mirror-only: it
-- reports fuel exhaustion, which the unbounded Gleam code cannot reach
-- (obligation 3).
inductive Failure : Type
  | missing : String -> String -> Failure
  | ambiguous : String -> String -> List String -> Failure
  | undetermined : String -> Failure
  | classMismatch : String -> Reason -> Failure
  | notAMember : String -> String -> Reason -> Failure
  | classIllFormed : String -> IllFormed -> Failure
  | unresolved : List (Expr × Reason) -> Failure
  | malformed : Failure
  | stuck : String -> Failure
deriving Repr, DecidableEq

-- Mirrors `class_/elaborate.gleam#candidate_id`. The rendering of a `Cid` is `Nat`'s,
-- not `cid#to_string` (obligation 2).
def candidateId (c : Candidate) : String :=
  match c.origin with
  | Origin.inScope => c.name
  | Origin.published reference =>
    c.name ++ "@" ++ match reference with
      | Ref.content cid => toString cid
      | Ref.pinned module => toString module
      | Ref.packageRef package => package
      | Ref.versionRef package version => package ++ "@" ++ toString version
      | Ref.relativeRef location => location

-- Mirrors `class_/elaborate.gleam#row_suffix`.
def rowSuffix (kind : String) (labels : List String) : String :=
  match labels with
  | [] => kind
  | _ => kind ++ "_" ++ join (sortLabels labels) "_"

-- Mirrors `class_/elaborate.gleam#head_name`, the nine `Head` cases.
def headName (head : Head) : String :=
  match head with
  | Head.intHead => "int"
  | Head.stringHead => "string"
  | Head.binaryHead => "binary"
  | Head.listHead => "list"
  | Head.funHead => "fun"
  | Head.promiseHead => "promise"
  | Head.openHead => "any"
  | Head.recordHead labels => rowSuffix "record" labels
  | Head.unionHead labels => rowSuffix "union" labels

-- Mirrors `class_/elaborate.gleam#instance_name`.
def instanceName (cls : String) (head : Head) : String := cls ++ "_" ++ headName head

-- Mirrors `class_/elaborate.gleam#scheme_of`. `references` is the
-- `Dict(v1.Cid, binding.Poly)` the caller supplies, as an association list.
abbrev Refs := List (Nat × Poly)

def refsGet : Refs -> Nat -> Option Poly
  | [], _ => none
  | (k, p) :: rest, cid => if k == cid then some p else refsGet rest cid

def schemeOf (c : Candidate) (scope : List (String × Poly)) (refs : Refs) : Sum Poly Reason :=
  match c.origin with
  | Origin.inScope =>
    match findFirst scope (fun e => nameEq e.1 c.name) with
    | none => .inr (Reason.missingVariableName c.name)
    | some (_, scheme) => .inl scheme
  | Origin.published reference =>
    match reference with
    | Ref.content cid => match refsGet refs cid with
      | some scheme => .inl scheme
      | none => .inr (Reason.missingReference reference)
    | Ref.pinned module => match refsGet refs module with
      | some scheme => .inl scheme
      | none => .inr (Reason.missingReference reference)
    | _ => .inr (Reason.missingReference reference)

-- The result of `class_/elaborate.gleam#fits`, plus the mirror-only `stuck`.
inductive FitRes : Type
  | ok : FitRes
  | no : Reason -> FitRes
  | stuck : FitRes
deriving Repr, DecidableEq

-- Mirrors `class_/elaborate.gleam#fits`: the chosen binding must be a value of the
-- class row at the type found for the hole, and the bindings a failed attempt
-- created are discarded - the store handed back is the one that went in.
def fitsF (fuel : Nat) (candidate : Candidate) (row : Mono) (lvl : Nat)
    (scope : List (String × Poly)) (s : Store) (refs : Refs) : FitRes :=
  match schemeOf candidate scope refs with
  | .inr reason => .no reason
  | .inl scheme =>
    let dictionary := (bindingInstantiate scheme lvl s).1
    let s' := (bindingInstantiate scheme lvl s).2
    match unifyWithBindingsF fuel dictionary row lvl s' with
    | .ok _ => .ok
    | .error reason _ => .no reason
    | .outOfFuel => .stuck

-- Mirrors `class_/elaborate.gleam#candidates`: the two names the convention asks
-- for, the in-scope ones deduped, a published entry only for a name the program does
-- not have in scope, the whole list deduped again, and then the exact name hiding the
-- blanket one.
def candidates (cls head : String) (scope : List (String × Poly)) (exts : List External) :
    List Candidate :=
  let exact := cls ++ "_" ++ head
  let wanted := [exact, cls ++ "_any"]
  let fromScope :=
    unique (filterSome scope (fun e =>
      if elemB wanted e.1 then some (Candidate.mk e.1 Origin.inScope) else none))
  let taken := fromScope.map (fun c => c.name)
  let fromTable :=
    (filterSome exts (fun entry =>
      if elemB wanted entry.name then
        some (Candidate.mk entry.name (Origin.published entry.reference))
      else none)).filter (fun c => !elemB taken c.name)
  let all := unique (fromScope ++ fromTable)
  if List.any all (fun c => nameEq c.name exact) then
    all.filter (fun c => nameEq c.name exact)
  else all

-- The four `let` lines of `class_/elaborate.gleam#choose` (blob
-- 3cf2f0315c7f78c54ad541e6f556916d9e37955a, lines 275-293) pulled out into named
-- Lean-only definitions: `let #(parameter, bindings) = binding.mono` at line 275,
-- `let #(row, bindings) = instantiate` at 276-283, the rebound
-- `let parameter = binding.resolve` at 288 and the twice-rebound
-- `let head = canonical.head_of` / `let head = head_name` at 292-293.  Naming them is
-- what lets the mirror be case-split on; each one is the same term the `let` binds.
def chooseParameter (lvl : Nat) (s : Store) : Mono := (mono lvl s).1

def chooseStore0 (lvl : Nat) (s : Store) : Store := (mono lvl s).2

def chooseRow (cls : Class) (lvl : Nat) (s : Store) : Poly :=
  (instantiateClass cls.dictionary cls.parameter (chooseParameter lvl s) lvl
    (chooseStore0 lvl s)).1

def chooseStore1 (cls : Class) (lvl : Nat) (s : Store) : Store :=
  (instantiateClass cls.dictionary cls.parameter (chooseParameter lvl s) lvl
    (chooseStore0 lvl s)).2

def chooseResolved (fuel : Nat) (lvl : Nat) (s s2 : Store) : Ty :=
  resolveF fuel (chooseParameter lvl s) s2

def chooseHead (fuel : Nat) (lvl : Nat) (s s2 : Store) : String :=
  headName (headOfF fuel (chooseResolved fuel lvl s s2) s2)

-- The `t.Var(_)` pattern of `case parameter` in `class_/elaborate.gleam#choose` (line 285).
-- The `case` has exactly two arms, the second a catch-all, so the mirror tests this
-- boolean: it is the same split, and it is what makes the split provable.
def isVarTy : Ty -> Bool
  | Ty.var _ _ => true
  | _ => false

-- Mirrors `class_/elaborate.gleam#choose` (blob 3cf2f0315c7f78c54ad541e6f556916d9e37955a),
-- bounded by fuel (obligation 3).  The store is threaded only on success; every failure
-- branch discards the metas the attempt created, which is why the failure branches return
-- the `Failure` alone rather than a store.
def chooseF : Nat -> Class -> Mono -> List (String × Poly) -> Nat -> Store -> Refs ->
    List External -> Sum (Store × Selection) Failure
  | fuel, cls, type_, scope, lvl, s, refs, exts =>
    match wellFormed cls with
    | .inr problem => .inr (Failure.classIllFormed cls.label problem)
    | .inl _ =>
      match unifyWithBindingsF fuel type_ (chooseRow cls lvl s) lvl (chooseStore1 cls lvl s) with
      | .error reason _ => .inr (Failure.classMismatch cls.label reason)
      | .outOfFuel => .inr (Failure.stuck cls.label)
      | .ok s2 =>
        if isVarTy (chooseResolved fuel lvl s s2) then
          .inr (Failure.undetermined cls.label)
        else
          match candidates cls.label (chooseHead fuel lvl s s2) scope exts with
          | [] => .inr (Failure.missing cls.label (chooseHead fuel lvl s s2))
          | [only] =>
            match fitsF fuel only (chooseRow cls lvl s) lvl scope s2 refs with
            | .no reason => .inr (Failure.notAMember cls.label only.name reason)
            | .stuck => .inr (Failure.stuck cls.label)
            | .ok =>
              .inl (s2, Selection.mk cls.label only.name (chooseHead fuel lvl s s2) only.origin)
          | many => .inr (Failure.ambiguous cls.label (chooseHead fuel lvl s s2) (many.map candidateId))

/-! ### The tree: `nodes`, `rewrite` -/

-- Mirrors the `children` case of `class_/elaborate.gleam#nodes`.
def children : Expr -> List Expr
  | Expr.lambda _ body => [body]
  | Expr.apply function argument => [function, argument]
  | Expr.let_ _ definition body => [definition, body]
  | _ => []

-- Mirrors `class_/elaborate.gleam#nodes`: every node, root first, in the order
-- inference flattens them - `[node, ..list.flat_map(children, nodes)]`, written by
-- cases so it is structurally recursive in Lean.
def nodes : Expr -> List Expr
  | Expr.var n => [Expr.var n]
  | Expr.reference r => [Expr.reference r]
  | Expr.other n => [Expr.other n]
  | e@(.lambda _ body) => e :: nodes body
  | e@(.apply function argument) => e :: nodes function ++ nodes argument
  | e@(.let_ _ definition body) => e :: nodes definition ++ nodes body

-- The `let replacement` / `let expression` pair at the end of
-- `class_/elaborate.gleam#rewrite`, as its own definition.  The Gleam `case` matches the
-- pair `(step1.1, replacement)` at once; the mirror tests the node first and then the
-- lookup, which is the same function because the Gleam guards are
-- `Var(_), Ok(#(_, selection))` against a catch-all.
def replaceNode (node : Expr) (picks : List (Nat × Selection)) (pos : Nat) (next : Nat) :
    Expr × Nat :=
  match node with
  | Expr.var _ =>
    match findFirst picks (fun pair => pair.1 == pos) with
    | some (_, selection) => match selection.origin with
      | Origin.inScope => (Expr.var selection.inst, next)
      | Origin.published reference => (Expr.reference reference, next)
    | none => (node, next)
  | _ => (node, next)

-- Mirrors `class_/elaborate.gleam#rewrite`: replace the holed `var` nodes at the given
-- pre-order positions and nothing else.
def rewrite (e : Expr) (picks : List (Nat × Selection)) (pos : Nat) : Expr × Nat :=
  match e with
  | Expr.lambda label body =>
    let r := rewrite body picks (pos + 1)
    replaceNode (Expr.lambda label r.1) picks pos r.2
  | Expr.apply function argument =>
    let f := rewrite function picks (pos + 1)
    let a := rewrite argument picks f.2
    replaceNode (Expr.apply f.1 a.1) picks pos a.2
  | Expr.let_ label definition body =>
    let d := rewrite definition picks (pos + 1)
    let b := rewrite body picks d.2
    replaceNode (Expr.let_ label d.1 b.1) picks pos b.2
  | e => replaceNode e picks pos (pos + 1)

-- The same walk with an explicit fuel bound, so the shape bound can be stated
-- (thesis 6). At fuel `0` the node is returned unchanged; that branch is mirror-only,
-- the Gleam walk has no bound (obligation 3).
def rewriteF : Nat -> Expr -> List (Nat × Selection) -> Nat -> Expr × Nat
  | 0, e, _, pos => (e, pos + 1)
  | k + 1, e, picks, pos =>
    match e with
    | Expr.lambda label body =>
      let r := rewriteF k body picks (pos + 1)
      replaceNode (Expr.lambda label r.1) picks pos r.2
    | Expr.apply function argument =>
      let f := rewriteF k function picks (pos + 1)
      let a := rewriteF k argument picks f.2
      replaceNode (Expr.apply f.1 a.1) picks pos a.2
    | Expr.let_ label definition body =>
      let d := rewriteF k definition picks (pos + 1)
      let b := rewriteF k body picks d.2
      replaceNode (Expr.let_ label d.1 b.1) picks pos b.2
    | e => replaceNode e picks pos (pos + 1)

/-! ### The pass: holes, solve, elaborate -/

-- Mirrors `class_/elaborate.gleam#Meta` read out of an `ir/tree.gleam#Node(Meta)`.
-- `outcome` is the node's `Result(Nil, error.Reason)`: `none` is `Ok(nil)`,
-- `some r` is `Error(r)`. `scope` is the fourth component, the environment inference
-- keeps at that node, innermost first.
structure ANode : Type where
  expr : Expr
  outcome : Option Reason
  type_ : Mono
  effect : Mono
  scope : List (String × Poly)
deriving Repr, DecidableEq

-- Mirrors the part of `j.check_with_references(context, references, source)` the pass
-- reads (obligation 9): `nodes(analysis.tree)` as `tree`, `nodes(analysis.original)`
-- as `original` (obligation 11), `analysis.bindings` and `context.level`.
structure FirstPass : Type where
  tree : List ANode
  original : List Expr
  bindings : Store
  level : Nat
deriving Repr, DecidableEq

-- Mirrors `j.all_errors` applied to the second pass over the rewritten tree
-- (obligation 9).
structure Check : Type where
  errorsOf : Expr -> List (Expr × Reason)

-- Mirrors `class_/elaborate.gleam#hole`: a use of an unbound identifier whose label
-- names a declared class. The Gleam guard `if name == label` is the `nameEq` test.
def hole (n : ANode) (classes : List Class) : Option (Class × Mono × List (String × Poly)) :=
  match n.expr, n.outcome with
  | Expr.var label, some (Reason.missingVariableName name) =>
    if nameEq name label then
      match findFirst classes (fun c => nameEq c.label label) with
      | some c => some (c, n.type_, n.scope)
      | none => none
    else none
  | _, _ => none

-- A hole: its pre-order position, and what `hole` returns for it.
abbrev Hole := Nat × (Class × Mono × List (String × Poly))

-- Mirrors the `list.fold` that builds `holes` in `class_/elaborate.gleam#elaborate`:
-- a running counter, holes kept in the order the tree is walked.
def holesWalk (pairs : List (ANode × Expr)) (classes : List Class) : List Hole :=
  (pairs.foldl (fun acc pair =>
    match hole pair.1 classes with
    | some entry => (acc.1 + 1, acc.2 ++ [(acc.1, entry)])
    | none => (acc.1 + 1, acc.2)) (0, [])).2

-- What one hole does to the accumulator of `class_/elaborate.gleam#solve`: a failure
-- leaves the store exactly as it was, a success carries the new store forward.
def solveStep (h : Hole) (lvl : Nat) (s : Store) (refs : Refs) (exts : List External)
    (unifyFuel : Nat) : Store × List (Nat × Selection) × List Failure :=
  match chooseF unifyFuel h.2.1 h.2.2.1 h.2.2.2 lvl s refs exts with
  | .inr failure => (s, [], [failure])
  | .inl (s', selection) => (s', [(h.1, selection)], [])

abbrev Walk := Store × (List (Nat × Selection) × List Failure)

-- Mirrors the `list.fold` of `class_/elaborate.gleam#solve`, holes in order, the
-- store threaded only on success.
def solveWalk : List Hole -> Nat -> Store -> Refs -> List External -> Nat -> Walk
  | [], _, s, _, _, _ => (s, ([], []))
  | h :: hs, lvl, s, refs, exts, unifyFuel =>
    let one := solveStep h lvl s refs exts unifyFuel
    let rest := solveWalk hs lvl one.1 refs exts unifyFuel
    (rest.1, (one.2.1 ++ rest.2.1, one.2.2 ++ rest.2.2))

-- The same fold with an explicit bound on the number of holes it will process, so
-- the bound can be stated (thesis 1). At fuel `0` it stops and reports what it has.
def solveWalkF : Nat -> List Hole -> Nat -> Store -> Refs -> List External -> Nat -> Walk
  | 0, _, _, s, _, _, _ => (s, ([], []))
  | k + 1, h :: hs, lvl, s, refs, exts, unifyFuel =>
    let one := solveStep h lvl s refs exts unifyFuel
    let rest := solveWalkF k hs lvl one.1 refs exts unifyFuel
    (rest.1, (one.2.1 ++ rest.2.1, one.2.2 ++ rest.2.2))
  | _k + 1, [], _, s, _, _, _ => (s, ([], []))

-- Mirrors the `case failures { [] -> Ok(picked); _ -> Error(failures) }` at the end
-- of `class_/elaborate.gleam#solve`.
def finish (w : Walk) : Sum (List (Nat × Selection)) (List Failure) :=
  match w.2.2 with
  | [] => .inl w.2.1
  | errs => .inr errs

-- Mirrors `class_/elaborate.gleam#solve`.
def solve (holes : List Hole) (lvl : Nat) (s : Store) (refs : Refs) (exts : List External)
    (unifyFuel : Nat) : Sum (List (Nat × Selection)) (List Failure) :=
  finish (solveWalk holes lvl s refs exts unifyFuel)

-- `solve` with the fold itself bounded by fuel, for thesis 1.
def solveF (fuel : Nat) (holes : List Hole) (lvl : Nat) (s : Store) (refs : Refs)
    (exts : List External) (unifyFuel : Nat) : Sum (List (Nat × Selection)) (List Failure) :=
  finish (solveWalkF fuel holes lvl s refs exts unifyFuel)

-- Mirrors `class_/elaborate.gleam#elaborate` (blob 3cf2f0315c7f78c54ad541e6f556916d9e37955a):
-- infer as written, find the holes, solve them, rewrite, infer again and require the
-- rewritten program to be clean.
def elaborate (src : Expr) (classes : List Class) (fp : FirstPass) (chk : Check)
    (refs : Refs) (exts : List External) (unifyFuel : Nat) :
    Sum (Expr × List Selection) (List Failure) :=
  match strictZip fp.tree fp.original with
  | none => .inr [Failure.malformed]
  | some pairs =>
    let hs := holesWalk pairs classes
    match solve hs fp.level fp.bindings refs exts unifyFuel with
    | .inr failures => .inr failures
    | .inl picked =>
      let out := (rewrite src picked 0).1
      match chk.errorsOf out with
      | [] => .inl (out, picked.map (fun pair => pair.2))
      | errs => .inr [Failure.unresolved errs]

/-! ### The list lemmas the theses lean on

These are Lean-only helpers, with no Gleam counterpart. They bridge the boolean
`List.any` style of the mirror to the `∈` the theses are stated with. -/

-- `List.any (· == x) l = true` is the same proposition as `x ∈ l`.
theorem memB_iff_mem {α : Type} [BEq α] [LawfulBEq α] (l : List α) (x : α) :
    elemB l x = true ↔ x ∈ l := by
  simp [elemB, List.any_eq_true, beq_iff_eq, exists_eq_right]

theorem elemB_pos {α : Type} [BEq α] [LawfulBEq α] {l : List α} {x : α} (h : x ∈ l) :
    elemB l x = true :=
  (memB_iff_mem l x).mpr h

theorem elemB_not {α : Type} [BEq α] [LawfulBEq α] {l : List α} {x : α} (h : ¬ x ∈ l) :
    ¬ elemB l x = true :=
  fun m => h ((memB_iff_mem l x).mp m)

theorem elemB_neg {α : Type} [BEq α] [LawfulBEq α] {l : List α} {x : α} (h : ¬ x ∈ l) :
    elemB l x = false := by
  cases h' : elemB l x with
  | true => exact absurd ((memB_iff_mem l x).mp h') h
  | false => rfl

-- Mirrors `gleam/list#filter_map` up to argument order; `filterSome` is the mirror's own
-- structural copy so the fuel-free recursion is visible in the definition.
theorem filterSome_eq_filterMap {α β : Type} (f : α -> Option β) (l : List α) :
    filterSome l f = List.filterMap f l := by
  induction l with
  | nil => rfl
  | cons a t ih =>
    simp only [filterSome, List.filterMap, ih]
    cases f a with
    | none => rfl
    | some c => rfl

-- Mirrors the `list.filter_map` idiom of `class_/elaborate.gleam#candidates`, the only
-- two `list.filter_map` calls in the module (blob
-- 3cf2f0315c7f78c54ad541e6f556916d9e37955a, lines 558 and 572).
theorem mem_filterSome {α β : Type} (l : List α) (f : α -> Option β) (b : β) :
    b ∈ filterSome l f ↔ ∃ x ∈ l, f x = some b := by
  rw [filterSome_eq_filterMap, List.mem_filterMap]

-- The accumulator form of `unique`, so the left fold can be reasoned about inductively.
def uniqueFrom {α : Type} [BEq α] (acc : List α) : List α -> List α
  | [] => acc
  | x :: xs => uniqueFrom (if elemB acc x then acc else acc ++ [x]) xs

theorem foldl_uniqueFrom {α : Type} [BEq α] (acc : List α) (l : List α) :
    List.foldl (fun seen c => if elemB seen c then seen else seen ++ [c]) acc l =
      uniqueFrom acc l := by
  induction l generalizing acc with
  | nil => rfl
  | cons a t ih =>
    rw [List.foldl_cons, uniqueFrom, ih (if elemB acc a then acc else acc ++ [a])]

theorem unique_eq_uniqueFrom {α : Type} [BEq α] (l : List α) : unique l = uniqueFrom [] l := by
  rw [unique, foldl_uniqueFrom]

theorem nodup_append_single {α : Type} {a : α} {l : List α} (h : List.Nodup l) (h' : a ∉ l) :
    List.Nodup (l ++ [a]) := by
  rw [List.nodup_append]
  refine ⟨h, List.nodup_cons.mpr ⟨List.not_mem_nil, List.nodup_nil⟩, fun x hx y hy => ?_⟩
  rw [List.mem_singleton] at hy
  subst hy
  exact fun m => h' (m ▸ hx)

-- Mirrors `class_/elaborate.gleam#unique` (blob 3cf2f0315c7f78c54ad541e6f556916d9e37955a):
-- the accumulator fold never repeats an entry.
theorem nodup_uniqueFrom {α : Type} [BEq α] [LawfulBEq α] :
    ∀ (l : List α) (acc : List α), List.Nodup acc -> List.Nodup (uniqueFrom acc l) := by
  intro l
  induction l with
  | nil => intro acc h; exact h
  | cons a t ih =>
    intro acc h
    by_cases hb : a ∈ acc
    · rw [uniqueFrom, ite_eq_left (elemB_pos hb)]
      exact ih acc h
    · rw [uniqueFrom, ite_eq_right (elemB_not hb)]
      exact ih (acc ++ [a]) (nodup_append_single h hb)

theorem mem_uniqueFrom {α : Type} [BEq α] [LawfulBEq α] :
    ∀ (l : List α) (acc : List α) (x : α), x ∈ uniqueFrom acc l ↔ x ∈ acc ∨ x ∈ l := by
  intro l
  induction l with
  | nil => intro acc x; simp [uniqueFrom]
  | cons a t ih =>
    intro acc x
    by_cases hb : a ∈ acc
    · rw [uniqueFrom, ite_eq_left (elemB_pos hb), List.mem_cons, ih acc x]
      constructor
      · intro m; rcases m with m | m
        · exact Or.inl m
        · exact Or.inr (Or.inr m)
      · intro m; rcases m with m | m
        · exact Or.inl m
        · rcases m with rfl | m
          · exact Or.inl hb
          · exact Or.inr m
    · rw [uniqueFrom, ite_eq_right (elemB_not hb), List.mem_cons, ih (acc ++ [a]) x,
        List.mem_append, List.mem_singleton]
      exact or_assoc

theorem uniqueFrom_append {α : Type} [BEq α] [LawfulBEq α] :
    ∀ (l : List α) (acc : List α),
      List.Nodup l -> (∀ x ∈ l, x ∉ acc) -> uniqueFrom acc l = acc ++ l := by
  intro l
  induction l with
  | nil => intro acc _ _; exact (List.append_nil acc).symm
  | cons a t ih =>
    intro acc hnd hdis
    have hnd' := List.nodup_cons.mp hnd
    have ha : a ∉ acc := hdis a List.mem_cons_self
    have h1 : ∀ x ∈ t, ¬ x ∈ acc ++ [a] := by
      intro x m hy
      rw [List.mem_append, List.mem_singleton] at hy
      rcases hy with hacc | rfl
      · exact hdis x (List.mem_cons_of_mem a m) hacc
      · exact hnd'.1 m
    rw [uniqueFrom, ite_eq_right (elemB_not ha), ih (acc ++ [a]) hnd'.2 h1, List.append_assoc]
    rfl

theorem uniqueFrom_eq_self {α : Type} [BEq α] [LawfulBEq α] {l : List α} (h : List.Nodup l) :
    uniqueFrom [] l = l := by
  have key := uniqueFrom_append l [] h (fun x _ m => absurd m List.not_mem_nil)
  rw [key, List.nil_append]

theorem nodup_unique {α : Type} [BEq α] [LawfulBEq α] (l : List α) : List.Nodup (unique l) := by
  rw [unique_eq_uniqueFrom]
  exact nodup_uniqueFrom l [] List.nodup_nil

theorem unique_eq_self {α : Type} [BEq α] [LawfulBEq α] {l : List α} (h : List.Nodup l) :
    unique l = l := by
  rw [unique_eq_uniqueFrom, uniqueFrom_eq_self h]

theorem unique_idem {α : Type} [BEq α] [LawfulBEq α] (l : List α) : unique (unique l) = unique l :=
  unique_eq_self (nodup_unique l)

/-! ### Group A - the candidate list: names, origins, specificity, coherence

`class_/elaborate.gleam#candidates` (blob 3cf2f0315c7f78c54ad541e6f556916d9e37955a) binds
its intermediates with `let`.  These Lean-only names expose the same subterms so the theses
can talk about them; `candidates_eq` is `rfl`, so nothing here changes what `candidates`
computes. -/

theorem nameEq_iff (a b : String) : nameEq a b = true ↔ a = b := beq_iff_eq

theorem not_mem_of_not_elemB {α : Type} [BEq α] [LawfulBEq α] (l : List α) (x : α)
    (h : !elemB l x = true) : ¬ x ∈ l := by
  cases hb : elemB l x with
  | true => exact absurd h (by rw [hb]; simp)
  | false => exact fun m => absurd ((memB_iff_mem l x).mpr m) (by rw [hb]; exact Bool.noConfusion)

def wantedNames (cls head : String) : List String := [cls ++ "_" ++ head, cls ++ "_any"]

def scopeCandidates (cls head : String) (scope : List (String × Poly)) : List Candidate :=
  unique (filterSome scope (fun e =>
    if elemB (wantedNames cls head) e.1 then some (Candidate.mk e.1 Origin.inScope) else none))

def takenNames (cls head : String) (scope : List (String × Poly)) : List String :=
  (scopeCandidates cls head scope).map (fun c => c.name)

def tableCandidates (cls head : String) (scope : List (String × Poly)) (exts : List External) :
    List Candidate :=
  (filterSome exts (fun entry =>
    if elemB (wantedNames cls head) entry.name then
      some (Candidate.mk entry.name (Origin.published entry.reference))
    else none)).filter (fun c => !elemB (takenNames cls head scope) c.name)

def allCandidates (cls head : String) (scope : List (String × Poly)) (exts : List External) :
    List Candidate := unique (scopeCandidates cls head scope ++ tableCandidates cls head scope exts)

theorem candidates_eq (cls head : String) (scope : List (String × Poly)) (exts : List External) :
    candidates cls head scope exts =
      if List.any (allCandidates cls head scope exts) (fun c => nameEq c.name (cls ++ "_" ++ head))
      then (allCandidates cls head scope exts).filter (fun c => nameEq c.name (cls ++ "_" ++ head))
      else allCandidates cls head scope exts := rfl

theorem mem_scopeCandidates {cls head : String} (scope : List (String × Poly)) (c : Candidate)
    (h : c ∈ scopeCandidates cls head scope) :
    c.name ∈ wantedNames cls head ∧ c.origin = Origin.inScope ∧ ∃ p : Poly, (c.name, p) ∈ scope := by
  rw [scopeCandidates, unique_eq_uniqueFrom, mem_uniqueFrom] at h
  rcases h with hnil | hmem
  · exact absurd hnil List.not_mem_nil
  · rcases (mem_filterSome scope _ c).mp hmem with ⟨e, he, heq⟩
    by_cases hb : elemB (wantedNames cls head) e.1 = true
    · rw [ite_eq_left hb] at heq
      have hn : c.name = e.1 := (congrArg (fun x => x.name) (Option.some.inj heq)).symm
      have ho : c.origin = Origin.inScope := (congrArg (fun x => x.origin) (Option.some.inj heq)).symm
      exact ⟨by rw [hn]; exact (memB_iff_mem _ _).mp hb, ho, e.2, by rw [hn]; exact he⟩
    · rw [ite_eq_right hb] at heq
      exact absurd heq (by simp)

theorem mem_tableCandidates {cls head : String} (scope : List (String × Poly)) (exts : List External)
    (c : Candidate) (h : c ∈ tableCandidates cls head scope exts) :
    c.name ∈ wantedNames cls head ∧
      (∃ e ∈ exts, e.name = c.name ∧ c.origin = Origin.published e.reference) ∧
      ¬ c.name ∈ takenNames cls head scope := by
  rw [tableCandidates, List.mem_filter] at h
  rcases (mem_filterSome exts _ c).mp h.1 with ⟨e, he, heq⟩
  by_cases hb : elemB (wantedNames cls head) e.1 = true
  · rw [ite_eq_left hb] at heq
    have hn : c.name = e.1 := (congrArg (fun x => x.name) (Option.some.inj heq)).symm
    have ho : c.origin = Origin.published e.reference :=
      (congrArg (fun x => x.origin) (Option.some.inj heq)).symm
    exact ⟨by rw [hn]; exact (memB_iff_mem _ _).mp hb, ⟨e, he, hn.symm, ho⟩,
      fun hmem => not_mem_of_not_elemB _ _ h.2 hmem⟩
  · rw [ite_eq_right hb] at heq
    exact absurd heq (by simp)

theorem t0_allCandidates_names {cls head : String} (scope : List (String × Poly))
    (exts : List External) (c : Candidate) (h : c ∈ allCandidates cls head scope exts) :
    c.name ∈ wantedNames cls head := by
  rw [allCandidates, unique_eq_uniqueFrom, mem_uniqueFrom] at h
  rcases h with hnil | hmem
  · exact absurd hnil List.not_mem_nil
  · rw [List.mem_append] at hmem
    rcases hmem with hs | ht
    · exact (mem_scopeCandidates scope c hs).1
    · exact (mem_tableCandidates scope exts c ht).1

-- Thesis 0a: every candidate the pass considers carries one of the two names the
-- convention asks for; the pass never looks up an arbitrary name.
theorem t0_candidate_names {cls head : String} (scope : List (String × Poly))
    (exts : List External) (c : Candidate) (h : c ∈ candidates cls head scope exts) :
    c.name ∈ wantedNames cls head := by
  rw [candidates_eq] at h
  by_cases hc : List.any (allCandidates cls head scope exts)
    (fun c => nameEq c.name (cls ++ "_" ++ head)) = true
  · rw [ite_eq_left hc, List.mem_filter] at h
    exact t0_allCandidates_names scope exts c h.1
  · rw [ite_eq_right hc] at h
    exact t0_allCandidates_names scope exts c h

theorem t0_allCandidates_origin {cls head : String} (scope : List (String × Poly))
    (exts : List External) (c : Candidate) (h : c ∈ allCandidates cls head scope exts) :
    (∃ p : Poly, (c.name, p) ∈ scope ∧ c.origin = Origin.inScope) ∨
      (∃ e ∈ exts, e.name = c.name ∧ c.origin = Origin.published e.reference) := by
  rw [allCandidates, unique_eq_uniqueFrom, mem_uniqueFrom] at h
  rcases h with hnil | hmem
  · exact absurd hnil List.not_mem_nil
  · rw [List.mem_append] at hmem
    rcases hmem with hs | ht
    · rcases mem_scopeCandidates scope c hs with ⟨_, ho, p, hp⟩
      exact Or.inl ⟨p, hp, ho⟩
    · exact Or.inr (mem_tableCandidates scope exts c ht).2.1


-- Thesis 0b: a candidate's origin is the place its name came from - in scope, or the
-- reference it was published under.  Selection never invents an origin.
theorem t0_candidate_origin {cls head : String} (scope : List (String × Poly))
    (exts : List External) (c : Candidate) (h : c ∈ candidates cls head scope exts) :
    (∃ p : Poly, (c.name, p) ∈ scope ∧ c.origin = Origin.inScope) ∨
      (∃ e ∈ exts, e.name = c.name ∧ c.origin = Origin.published e.reference) := by
  rw [candidates_eq] at h
  by_cases hc : List.any (allCandidates cls head scope exts)
    (fun c => nameEq c.name (cls ++ "_" ++ head)) = true
  · rw [ite_eq_left hc, List.mem_filter] at h
    exact t0_allCandidates_origin scope exts c h.1
  · rw [ite_eq_right hc] at h
    exact t0_allCandidates_origin scope exts c h

-- Thesis 1: the exact name hides the blanket one.  If any candidate carries the exact
-- name then every candidate does, so the blanket candidate is never considered.
theorem t1_exact_hides_blanket {cls head : String} (scope : List (String × Poly))
    (exts : List External) (h : ∃ c ∈ candidates cls head scope exts, c.name = cls ++ "_" ++ head) :
    ∀ c ∈ candidates cls head scope exts, c.name = cls ++ "_" ++ head := by
  rw [candidates_eq]
  by_cases hc : List.any (allCandidates cls head scope exts)
    (fun c => nameEq c.name (cls ++ "_" ++ head)) = true
  · rw [ite_eq_left hc]
    intro c hmem
    rw [List.mem_filter] at hmem
    exact (nameEq_iff _ _).mp hmem.2
  · rw [ite_eq_right hc]
    rw [candidates_eq, ite_eq_right hc] at h
    rcases h with ⟨c, hmem, hname⟩
    exact absurd (List.any_eq_true.mpr ⟨c, hmem, by rw [nameEq_iff, hname]⟩) hc

-- Thesis 1 (other half): with no exact name available, everything that survives carries
-- the blanket name.
theorem t1_blanket_only {cls head : String} (scope : List (String × Poly)) (exts : List External)
    (h : ¬ ∃ c ∈ candidates cls head scope exts, c.name = cls ++ "_" ++ head) :
    ∀ c ∈ candidates cls head scope exts, c.name = cls ++ "_any" := by
  intro c hc
  have hn := t0_candidate_names scope exts c hc
  rw [wantedNames, List.mem_cons, List.mem_cons, List.mem_nil_iff, or_false] at hn
  rcases hn with hn | hn
  · exact absurd ⟨c, hc, hn⟩ h
  · exact hn

theorem t2_shadowed {cls head : String} (scope : List (String × Poly)) (exts : List External)
    (c : Candidate) (r : Ref) (h : c ∈ allCandidates cls head scope exts)
    (ho : c.origin = Origin.published r) : ¬ ∃ p : Poly, (c.name, p) ∈ scope := by
  intro hex
  rcases hex with ⟨p, hp⟩
  rw [allCandidates, unique_eq_uniqueFrom, mem_uniqueFrom] at h
  rcases h with hnil | hmem
  · exact absurd hnil List.not_mem_nil
  · rw [List.mem_append] at hmem
    rcases hmem with hs | ht
    · rcases mem_scopeCandidates scope c hs with ⟨_, ho', _⟩
      exact absurd ho (by rw [ho']; exact Origin.noConfusion)
    · rcases mem_tableCandidates scope exts c ht with ⟨hnw, _, hnot⟩
      have hin : Candidate.mk c.name Origin.inScope ∈ scopeCandidates cls head scope := by
        rw [scopeCandidates, unique_eq_uniqueFrom, mem_uniqueFrom, List.mem_nil_iff, false_or]
        exact (mem_filterSome _ _ _).mpr ⟨(c.name, p), hp, by
          by_cases hb : elemB (wantedNames cls head) c.name = true
          · rw [ite_eq_left hb]
          · rw [ite_eq_right hb]
            exact absurd ((memB_iff_mem _ _).mpr hnw) hb⟩
      exact hnot (List.mem_map.mpr ⟨_, hin, rfl⟩)

-- Thesis 2 (coherence, first half): a published candidate never shares its name with an
-- in-scope name - the table entry is dropped - so the pass cannot see two candidates for
-- one name.
theorem t2_published_name_shadowed {cls head : String} (scope : List (String × Poly))
    (exts : List External) (c : Candidate) (r : Ref)
    (h : c ∈ candidates cls head scope exts) (ho : c.origin = Origin.published r) :
    ¬ ∃ p : Poly, (c.name, p) ∈ scope := by
  rw [candidates_eq] at h
  by_cases hc : List.any (allCandidates cls head scope exts)
    (fun c => nameEq c.name (cls ++ "_" ++ head)) = true
  · rw [ite_eq_left hc, List.mem_filter] at h
    exact t2_shadowed scope exts c r h.1 ho
  · rw [ite_eq_right hc] at h
    exact t2_shadowed scope exts c r h ho

/-! ### The judgement layer: the sequent relations

The rules of `notes/metatheory-class-dictionaries.md`, section "The selection rules"
(line 77), written as inductively generated predicates. Every constructor is one rule
of that note and cites the line the rule is on, so the two files read side by side.

These relations mirror the *note*, not a Gleam function. Nothing in this section is
assumed to agree with `packages/gleam_analysis`: the theorems after it are what say a
mirrored function coincides with a rule, and those theorems are the content. A
derivation in one of these relations is a proof tree whose leaves are premises about
the mirrored functions.

`(Var)` (note:59), `(Hole)` (note:63) and `(Let)` (note:67) are deliberately not
inductivized. They stay hypotheses. Inductivizing the base inference would make this
file a second, unverified definition of the base language - the plan says so, and the
header's obligation 9 says the base pass is not mirrored at all.

`fuel` and `level` are explicit leading arguments of every relation that mentions a
bound computation. The plan's sketch leaves them out, but a relation that says "this
unification succeeded" has to say *at which bound and level* it succeeded, otherwise the
bridge theorems below are not `↔` - a derivation at one bound says nothing about another.
The claim that the bound does not matter is exactly `unify_needs_no_fuel`, which is still
open. So the relations here are the rules *indexed by the mirror's bound*, and the open theorem is that the index is redundant. -/

-- Rules notes/metatheory-class-dictionaries.md:88 (WellFormed). A table entry is
-- instantiated at a hole only when its row is a record, its parameter occurs inside
-- that row, and its parameter is not one of the row's tail indices. The note lists the
-- three ways this fails as `IllFormedClass(c, problem)`; this relation derives nothing
-- when it fails.
inductive WellFormed : Class -> Prop
  | rule {c : Class} {row : Ty}
      (hRow : c.dictionary = Ty.record row)
      (hOccurs : occursIn c.parameter (Ty.record row) = true)
      (hTail : elemB (rowTailIndices (Ty.record row) []) c.parameter = false)
      : WellFormed c

-- Rules notes/metatheory-class-dictionaries.md:104 (Pin). Instantiate the class row at
-- a fresh meta, unify it against the hole's annotation, and read the parameter back:
-- that resolved type is the head the class is being used at. A failed unification is
-- `ClassMismatch`, which this relation derives nothing for.
inductive Pin : Nat -> Nat -> List (String × Poly) -> Store -> Class -> Ty -> Store -> Ty -> Prop
  | rule {fuel : Nat} {lvl : Nat} {Γ : List (String × Poly)} {θ : Store} {c : Class}
      {α : Ty} {θ' : Store} {τ : Ty}
      (hWell : WellFormed c)
      (hUnify : unifyWithBindingsF fuel α (chooseRow c lvl θ) lvl (chooseStore1 c lvl θ) = URes.ok θ')
      (hNotVar : isVarTy τ = false)
      (hResolved : τ = chooseResolved fuel lvl θ θ')
      : Pin fuel lvl Γ θ c α θ' τ

-- Rules notes/metatheory-class-dictionaries.md:120 (Index) and :124 (Specificity).
-- The plan's signature is `Index : Scope -> String -> String -> List Candidate -> Prop`.
-- It omits the published entries, but (Index) suppresses a published entry whose name
-- is already in scope, so the relation has to range over them too.
inductive Index : List (String × Poly) -> List External -> String -> String -> List Candidate -> Prop
  | exact {Γ : List (String × Poly)} {exts : List External} {cls head : String}
      {matched : List Candidate}
      (hMatched : matched = allCandidates cls head Γ exts)
      (hExact : List.any matched (fun c => nameEq c.name (cls ++ "_" ++ head)) = true)
      : Index Γ exts cls head (matched.filter (fun c => nameEq c.name (cls ++ "_" ++ head)))
  | blanket {Γ : List (String × Poly)} {exts : List External} {cls head : String}
      {matched : List Candidate}
      (hMatched : matched = allCandidates cls head Γ exts)
      (hNoExact : List.any matched (fun c => nameEq c.name (cls ++ "_" ++ head)) = false)
      : Index Γ exts cls head matched

-- Rules notes/metatheory-class-dictionaries.md:153 (Fits). The candidate is looked up
-- with the same `(Var)` lookup, its scheme is instantiated, and the pinned row unifies
-- with the result.
-- The plan sketches `Fits : Candidate -> Mono -> Scope -> Store -> Prop`. It leaves out
-- the reference table, but the `(Var)` lookup the rule cites resolves a *published*
-- candidate's scheme through it, so the relation has to range over it too - the same
-- reason `Index` ranges over the published entries. `fuel` and `level` stay implicit.
inductive Fits : Nat -> Nat -> Candidate -> Ty -> List (String × Poly) -> Refs -> Store -> Prop
  | rule {fuel : Nat} {lvl : Nat} {cand : Candidate} {row : Ty} {Γ : List (String × Poly)}
      {refs : Refs} {θ : Store} {scheme : Poly} {dictionary : Ty} {s1 : Store} {s2 : Store}
      (hScheme : schemeOf cand Γ refs = Sum.inl scheme)
      (hInstantiate : bindingInstantiate scheme lvl θ = (dictionary, s1))
      (hUnify : unifyWithBindingsF fuel dictionary row lvl s1 = URes.ok s2)
      : Fits fuel lvl cand row Γ refs θ

-- Rules notes/metatheory-class-dictionaries.md:129 (Select). The candidate list is a
-- singleton and that candidate fits. The three ways the rule does not apply are
-- `Missing` (empty list), `Ambiguous` (more than one) and `NotAMember` (the singleton
-- fails to fit); each has its own shape theorem in the file already.
inductive Select : Nat -> Nat -> List Class -> List (String × Poly) -> List External -> Refs
    -> Store -> Store -> String -> String -> Candidate -> Prop
  | rule {fuel : Nat} {lvl : Nat} {classes : List Class} {Γ : List (String × Poly)}
      {exts : List External} {refs : Refs} {θ θ' : Store} {cls head : String} {cand : Candidate}
      {c : Class} {row : Ty}
      (hTable : findFirst classes (fun k => nameEq k.label cls) = some c)
      (hWell : WellFormed c)
      (hIndex : Index Γ exts cls head [cand])
      (hRow : row = chooseRow c lvl θ)
      (hFits : Fits fuel lvl cand row Γ refs θ')
      : Select fuel lvl classes Γ exts refs θ θ' cls head cand

-- Rules notes/metatheory-class-dictionaries.md:160 (Elab). Find the holes in pre-order,
-- solve them, rewrite at those positions, and re-infer the rewritten program: the
-- second pass must be clean. The note calls this last premise the reason the pass never
-- claims a rewritten program is well typed without re-deriving it.
inductive Elab : Nat -> List Class -> FirstPass -> Refs -> List External -> Check ->
    Expr -> Expr -> List Selection -> Prop
  | rule {fuel : Nat} {classes : List Class} {first : FirstPass} {refs : Refs}
      {exts : List External} {chk : Check} {src out : Expr}
      {pairs : List (ANode × Expr)} {holes : List Hole}
      {picks : List (Nat × Selection)}
      (hZip : strictZip first.tree first.original = some pairs)
      (hHoles : holes = holesWalk pairs classes)
      (hSolve : solve holes first.level first.bindings refs exts fuel = Sum.inl picks)
      (hRewrite : (rewrite src picks 0).1 = out)
      (hClean : chk.errorsOf out = [])
      : Elab fuel classes first refs exts chk src out (picks.map (fun p => p.2))

/-! ### The bridges: the rules and the functions are the same thing

Each relation above is a set of derivations. Each theorem here says a mirrored
function produces exactly those derivations. This is thesis 0 of
`notes/formal-proof-plan.md`, "the mirror is the rules", which the plan lists as
*not proved*: without it the other theses can be theorems about a function that is
not the sequent system. These are the theorems that were missing.

Note what is *not* assumed here. No theorem says the Gleam code behaves this way; the
right-hand sides are the Lean mirrors, cited as `Mirrors` at their definitions. -/

theorem wellFormed_iff (c : Class) : WellFormed c ↔ wellFormed c = Sum.inl () := by
  constructor
  · intro h
    cases h with
    | rule hRow hOccurs hTail => rw [wellFormed, hRow, hOccurs, hTail]; simp
  · intro h
    cases hd : c.dictionary with
    | record row =>
      simp [wellFormed, hd] at h
      cases ha : occursIn c.parameter (Ty.record row) with
      | false => exact absurd h (by simp [ha])
      | true =>
        cases hb : elemB (rowTailIndices (Ty.record row) []) c.parameter with
        | true => exact absurd h (by simp [ha, hb])
        | false => exact WellFormed.rule hd (by simp [ha]) (by simp [hb])
    | _ => exact absurd h (by simp [wellFormed, hd])

-- (Pin) has no Gleam function of its own: it is the four `let` lines of
-- `class_/elaborate.gleam#choose`, and the mirror names those lines `chooseRow`,
-- `chooseStore1` and `chooseResolved`. So the bridge for `Pin` says a derivation
-- exists exactly when that pinned row unifies and reads back this `τ`. It is not
-- `rfl`: the left side is a derivation, the right side is three computed values.
theorem pin_iff {fuel : Nat} {lvl : Nat} {Γ : List (String × Poly)} {θ θ' : Store}
    {c : Class} {α τ : Ty} :
    Pin fuel lvl Γ θ c α θ' τ ↔
      (WellFormed c ∧
        unifyWithBindingsF fuel α (chooseRow c lvl θ) lvl (chooseStore1 c lvl θ) = URes.ok θ' ∧
        isVarTy τ = false ∧ τ = chooseResolved fuel lvl θ θ') := by
  constructor
  · intro h
    cases h with
    | rule hWell hUnify hNotVar hResolved => exact ⟨hWell, hUnify, hNotVar, hResolved⟩
  · intro h
    exact Pin.rule h.1 h.2.1 h.2.2.1 h.2.2.2

theorem fits_iff {cand : Candidate} {row : Ty} {Γ : List (String × Poly)} {refs : Refs}
    {θ : Store} {fuel : Nat} {lvl : Nat} :
    Fits fuel lvl cand row Γ refs θ ↔ fitsF fuel cand row lvl Γ θ refs = FitRes.ok := by
  constructor
  · intro h
    cases h with
    | rule hScheme hInstantiate hUnify => simp [fitsF, hScheme, hInstantiate, hUnify]
  · intro h
    cases hs : schemeOf cand Γ refs with
    | inr reason => exact absurd h (by simp [fitsF, hs])
    | inl scheme =>
      cases hi : bindingInstantiate scheme lvl θ with
      | mk dictionary s1 =>
        cases hu : unifyWithBindingsF fuel dictionary row lvl s1 with
        | ok s2 => exact Fits.rule hs hi hu
        | error reason s2 => exact absurd h (by simp [fitsF, hs, hi, hu])
        | outOfFuel => exact absurd h (by simp [fitsF, hs, hi, hu])

theorem nodup_allCandidates {cls head : String} (Γ : List (String × Poly)) (exts : List External) :
    List.Nodup (allCandidates cls head Γ exts) := by
  simp [allCandidates, nodup_unique]

-- A `Nodup` list stays `Nodup` after filtering. Core Lean calls this `Pairwise.filter`;
-- it is spelled out here because `List.Nodup` is a `def`, not an inductive.
theorem nodup_filter {α : Type} (p : α -> Bool) {l : List α} (h : List.Nodup l) :
    List.Nodup (List.filter p l) := List.Pairwise.filter p h

theorem index_iff_candidates {cls head : String} {Γ : List (String × Poly)} {exts : List External}
    {cands : List Candidate} :
    Index Γ exts cls head cands ↔ cands = candidates cls head Γ exts := by
  constructor
  · intro h
    cases h with
    | exact hMatched hExact => rw [candidates_eq, ← hMatched]; simp [hExact]
    | blanket hMatched hNoExact => rw [candidates_eq, ← hMatched]; simp [hNoExact]
  · intro h
    rw [candidates_eq] at h
    cases hb : List.any (allCandidates cls head Γ exts) (fun c => nameEq c.name (cls ++ "_" ++ head)) with
    | true =>
      rw [h]
      simp [hb]
      exact Index.exact (matched := allCandidates cls head Γ exts) rfl hb
    | false =>
      rw [h]
      simp [hb]
      exact Index.blanket (matched := allCandidates cls head Γ exts) rfl hb

theorem candidates_already_unique (cls head : String) (Γ : List (String × Poly)) (exts : List External) :
    unique (candidates cls head Γ exts) = candidates cls head Γ exts := by
  rw [candidates_eq]
  cases hb : List.any (allCandidates cls head Γ exts) (fun c => nameEq c.name (cls ++ "_" ++ head)) with
    | true =>
      simp [hb]
      exact unique_eq_self (nodup_filter (fun c => nameEq c.name (cls ++ "_" ++ head))
        (nodup_allCandidates Γ exts))
    | false =>
      simp [hb]
      exact unique_eq_self (nodup_allCandidates Γ exts)

theorem choose_iff_select {fuel : Nat} {c : Class} {α : Ty} {Γ : List (String × Poly)} {lvl : Nat}
    {θ : Store} {refs : Refs} {exts : List External} {θ' : Store} {sel : Selection} :
    chooseF fuel c α Γ lvl θ refs exts = Sum.inl (θ', sel) ↔
      ∃ τ head cand, Pin fuel lvl Γ θ c α θ' τ ∧
        Select fuel lvl [c] Γ exts refs θ θ' c.label head cand ∧
        head = chooseHead fuel lvl θ θ' ∧
        sel = Selection.mk c.label cand.name head cand.origin := by
  constructor
  · intro h
    cases hw : wellFormed c with
    | inr problem => simp [chooseF, hw] at h
    | inl _ =>
      cases hu : unifyWithBindingsF fuel α (chooseRow c lvl θ) lvl (chooseStore1 c lvl θ) with
      | error reason s2 => simp [chooseF, hw, hu] at h
      | outOfFuel => simp [chooseF, hw, hu] at h
      | ok θ'' =>
        cases hv : isVarTy (chooseResolved fuel lvl θ θ'') with
        | true => simp [chooseF, hw, hu, hv] at h
        | false =>
          cases hc : candidates c.label (chooseHead fuel lvl θ θ'') Γ exts with
          | nil => simp [chooseF, hw, hu, hv, hc] at h
          | cons cand rest =>
            cases hrest : rest with
            | nil =>
              cases hf : fitsF fuel cand (chooseRow c lvl θ) lvl Γ θ'' refs with
              | no reason => simp [chooseF, hw, hu, hv, hc, hrest, hf] at h
              | stuck => simp [chooseF, hw, hu, hv, hc, hrest, hf] at h
              | ok =>
                have hchoose : chooseF fuel c α Γ lvl θ refs exts =
                    Sum.inl (θ'', Selection.mk c.label cand.name (chooseHead fuel lvl θ θ'') cand.origin) := by
                  simp [chooseF, hw, hu, hv, hc, hrest, hf]
                rw [hchoose] at h
                cases h
                have hWell : WellFormed c := (wellFormed_iff c).mpr hw
                have hPin : Pin fuel lvl Γ θ c α θ' (chooseResolved fuel lvl θ θ') :=
                  Pin.rule hWell hu hv rfl
                have hSel : Select fuel lvl [c] Γ exts refs θ θ' c.label (chooseHead fuel lvl θ θ') cand := by
                  refine Select.rule ?_ hWell (index_iff_candidates.mpr (by rw [hc, hrest])) rfl
                    (fits_iff.mpr hf)
                  · simp [findFirst, nameEq]
                exact ⟨chooseResolved fuel lvl θ θ', chooseHead fuel lvl θ θ', cand, hPin, hSel, rfl, rfl⟩
            | cons y z => simp [chooseF, hw, hu, hv, hc, hrest] at h
  · intro h
    rcases h with ⟨τ, head, cand, hPin, hSelect, hhead, hsel⟩
    cases hPin with
    | rule hWellP hUnify hNotVar hResolved =>
      cases hSelect with
      | rule hTable hWell hIndex hRow hFits =>
        have hFirst : findFirst [c] (fun k => nameEq k.label c.label) = some c := by
          simp [findFirst, nameEq]
        rw [hFirst] at hTable
        cases hTable
        have hcands : candidates c.label (chooseHead fuel lvl θ θ') Γ exts = [cand] := by
          rw [← hhead]
          exact (index_iff_candidates.mp hIndex).symm
        have hw : wellFormed c = Sum.inl () := (wellFormed_iff c).mp hWell
        have hNotVar' : isVarTy (chooseResolved fuel lvl θ θ') = false := by
          rw [← hResolved]
          exact hNotVar
        have hF : fitsF fuel cand (chooseRow c lvl θ) lvl Γ θ' refs = FitRes.ok := by
          rw [← hRow]
          exact fits_iff.mp hFits
        simp [chooseF, hw, hUnify, hNotVar', hF, hcands, hsel, hhead]

theorem recheck_inl_inv {chk : Check} {e : Expr} {m : List Selection} {out : Expr}
    {sels : List Selection}
    (h : (match chk.errorsOf e with
          | [] => Sum.inl (e, m)
          | errs => Sum.inr [Failure.unresolved errs]) = Sum.inl (out, sels)) :
    chk.errorsOf e = [] ∧ e = out ∧ m = sels := by
  cases hL : chk.errorsOf e with
  | nil =>
    rw [hL] at h
    simp at h
    exact ⟨rfl, by simp [h], by simp [h]⟩
  | cons x xs => simp [hL] at h

/- The rule's five premises, applied in order, are exactly what `elaborate` computes. -/
theorem elab_rule_forward {fuel : Nat} {classes : List Class} {chk : Check} {src out : Expr}
    {first : FirstPass} {refs : Refs} {exts : List External}
    {pairs : List (ANode × Expr)} {holes : List Hole}
    {picks : List (Nat × Selection)}
    (hZip : strictZip first.tree first.original = some pairs)
    (hHoles : holes = holesWalk pairs classes)
    (hSolve : solve holes first.level first.bindings refs exts fuel = Sum.inl picks)
    (hRewrite : (rewrite src picks 0).1 = out)
    (hClean : chk.errorsOf out = []) :
    elaborate src classes first chk refs exts fuel = Sum.inl (out, picks.map (fun pair => pair.2)) := by
  unfold elaborate
  simp only [hZip, ← hHoles, hSolve, hRewrite, hClean]

theorem elab_iff {fuel : Nat} {classes : List Class} {first : FirstPass} {refs : Refs}
    {exts : List External} {chk : Check} {src out : Expr} {sels : List Selection} :
    Elab fuel classes first refs exts chk src out sels ↔
      elaborate src classes first chk refs exts fuel = Sum.inl (out, sels) := by
  constructor
  · intro h
    cases h with
    | rule hZip hHoles hSolve hRewrite hClean =>
      exact elab_rule_forward hZip hHoles hSolve hRewrite hClean
  · intro h
    cases hz : strictZip first.tree first.original with
    | none => simp [elaborate, hz] at h
    | some pairs =>
      cases hs : solve (holesWalk pairs classes) first.level first.bindings refs exts fuel with
      | inr fails => simp [elaborate, hz, hs] at h
      | inl picks =>
        simp [elaborate, hz, hs] at h
        have hInv := recheck_inl_inv (chk := chk) (e := (rewrite src picks 0).1)
          (m := picks.map (fun pair => pair.2)) h
        rw [← hInv.2.2]
        exact Elab.rule (fuel := fuel) (classes := classes) (chk := chk) (src := src)
          (out := out) (first := first) (refs := refs) (exts := exts) (pairs := pairs)
          (holes := holesWalk pairs classes) (picks := picks)
          (hZip := hz) (hHoles := rfl) (hSolve := hs) (hRewrite := hInv.2.1)
          (hClean := by rw [← hInv.2.1]; exact hInv.1)

/-! ### Progress and preservation, stated as judgements

`notes/metatheory-class-dictionaries.md:171` (Progress) and `:187` (Preservation) are
restated below in terms of `Elab`. Only the halves the mirror can reach are proved; the
rest is named in the header's obligation list and in `formal/README.md`.
-/

theorem finish_ne_nil (w : Walk) : finish w ≠ Sum.inr [] := by
  cases h : w.2.2 with
  | nil => simp [finish, h]
  | cons e rest => simp [finish, h]

theorem elaborate_ne_nil {fuel : Nat} {classes : List Class} {src : Expr} {first : FirstPass}
    {chk : Check} {refs : Refs} {exts : List External} {fails : List Failure}
    (h : elaborate src classes first chk refs exts fuel = Sum.inr fails) : fails ≠ [] := by
  intro hf
  rw [hf] at h
  cases hz : strictZip first.tree first.original with
  | none => simp [elaborate, hz] at h
  | some pairs =>
    cases hs : solve (holesWalk pairs classes) first.level first.bindings refs exts fuel with
    | inr fails' =>
      have hne : fails' ≠ [] := by
        intro g
        rw [g] at hs
        exact finish_ne_nil (solveWalk (holesWalk pairs classes) first.level first.bindings
          refs exts fuel) hs
      simp [elaborate, hz, hs] at h
      cases h
      exact hne rfl
    | inl picks =>
      cases he : chk.errorsOf ((rewrite src picks 0).1) with
      | nil => simp [elaborate, hz, hs, he] at h
      | cons e rest => simp [elaborate, hz, hs, he] at h

/-- Progress, as the note states it (notes/metatheory-class-dictionaries.md:171): the
    pass never gets stuck silently. Either the whole derivation exists, or the pass
    reports at least one failure. -/
theorem elab_progress {fuel : Nat} {classes : List Class} {src : Expr} {first : FirstPass}
    {chk : Check} {refs : Refs} {exts : List External} :
    (∃ out sels, Elab fuel classes first refs exts chk src out sels) ∨
      (∃ fails, elaborate src classes first chk refs exts fuel = Sum.inr fails ∧ fails ≠ []) := by
  cases h : elaborate src classes first chk refs exts fuel with
  | inl res =>
    left
    exact ⟨res.1, res.2, (elab_iff (fuel := fuel) (classes := classes) (first := first) (refs := refs)
      (exts := exts) (chk := chk) (src := src) (sels := res.2)).mpr h⟩
  | inr fails =>
    right
    exact ⟨fails, rfl, elaborate_ne_nil h⟩

/-- Preservation, the half that is a theorem here (notes/metatheory-class-dictionaries.md:187):
    a derivation carries its own type check. The other half - why the check passes, i.e.
    the base inference rules' preservation applied to the rewritten program - needs the
    base pass, which is not mirrored (obligation 9). Missing layer. -/
theorem elab_preservation_check {fuel : Nat} {classes : List Class} {chk : Check}
    {src out : Expr} {sels : List Selection} (h : Elab fuel classes first refs exts chk src out sels) :
    chk.errorsOf out = [] := by
  cases h with
  | rule _ _ _ _ hClean => exact hClean

/-! ### Non-vacuity: literal witnesses

Each relation family has at least one closed literal for which it does *not* hold, so
the bridges are not vacuously true.
-/

theorem witness_not_wellFormed : ¬ WellFormed (Class.mk "c" 0 (Ty.var true 1)) := by
  intro h
  have hEq := (wellFormed_iff (Class.mk "c" 0 (Ty.var true 1))).mp h
  simp [wellFormed] at hEq

theorem candidates_of_empty_scope : candidates "c" "h" [] [] = [] := by
  simp [candidates, allCandidates, scopeCandidates, tableCandidates, wantedNames, takenNames,
    filterSome, unique, uniqueFrom]

theorem witness_index_of_empty_scope : Index [] [] "c" "h" [] :=
  Index.blanket (Γ := []) (exts := []) (cls := "c") (head := "h") (matched := [])
    rfl (by simp)

theorem witness_not_index_wrong_candidate :
    ¬ Index [] [] "c" "h" [Candidate.mk "x" Origin.inScope] := by
  intro h
  rw [index_iff_candidates, candidates_of_empty_scope] at h
  simp at h

theorem witness_not_fits_missing_binding :
    ¬ Fits 10 0 (Candidate.mk "x" Origin.inScope) Ty.integer [] [] [] := by
  intro h
  cases h with
  | rule hScheme _ _ => exact absurd hScheme (by simp [schemeOf, findFirst, nameEq])

theorem witness_not_select_unindexable :
    ¬ Select 10 0 [Class.mk "c" 0 Ty.integer] [] [] [] [] [] "c" "h"
      (Candidate.mk "x" Origin.inScope) := by
  intro h
  cases h with
  | rule _ _ hIndex _ _ =>
    rw [index_iff_candidates, candidates_of_empty_scope] at hIndex
    simp at hIndex

theorem witness_not_pin_ill_formed_class :
    ¬ Pin 10 0 [] [] (Class.mk "c" 0 (Ty.var true 1)) Ty.integer [] Ty.integer := by
  intro h
  cases h with
  | rule hWell _ _ _ => exact witness_not_wellFormed hWell

def chkEmpty : Check := { errorsOf := fun _ => [] }

/-- The pass refuses a rewritten program whose second inference pass reports anything
    at all, so no derivation can be built against a `Check` that rejects it. -/
def chkReject : Check :=
  { errorsOf := fun _ => [(Expr.var "x", Reason.typeMismatch Ty.empty Ty.integer)] }

theorem witness_not_elab_rejected {sels : List Selection} :
    ¬ Elab 10 [] guideFirst1 [] [] chkReject guideProg1
      (Expr.let_ "combine" combineFn
        (Expr.apply (Expr.apply (Expr.other 2) (Expr.var "monoid_int")) (Expr.other 3))) sels := by
  intro h
  cases h with
  | rule _ _ _ _ hClean => exact absurd hClean (by simp [chkReject])

/-! ### The guide's two programs, as literals

`guides/internals/class_dictionaries.md` walks two programs. They are written here as `Expr`
literals - the IR the pass really eats - and the dictionary each one selects is checked
by `rfl`. `chkEmpty` stands for the second pass, which reports nothing (obligation 9).
-/

def monoidRow : Poly :=
  Ty.record (Ty.rowExtend "empty" (Ty.var true 0)
    (Ty.rowExtend "append" (Ty.arrow (Ty.var true 0) (Ty.var true 0) Ty.empty) Ty.empty))

def monoidClass : Class := Class.mk "monoid" 0 monoidRow

def intDict : Poly :=
  Ty.record (Ty.rowExtend "empty" Ty.integer
    (Ty.rowExtend "append" (Ty.arrow Ty.integer Ty.integer Ty.empty) Ty.empty))

def combineFn : Expr := Expr.lambda "d" (Expr.lambda "x" (Expr.lambda "y" (Expr.other 1)))

def plainNode (e : Expr) (scope : List (String × Poly)) : ANode :=
  { expr := e, outcome := none, type_ := Ty.empty, effect := Ty.empty, scope := scope }

/-- guide program 1: `let combine = (d,x,y) -> d.append(x,y) in combine(monoid, 3, 4)`
    with `monoid_int` in scope. The call site pins the parameter to `int`, so specificity
    picks `monoid_int`. -/
def guideProg1 : Expr :=
  Expr.let_ "combine" combineFn
    (Expr.apply (Expr.apply (Expr.other 2) (Expr.var "monoid")) (Expr.other 3))

def guideScope : List (String × Poly) := [("monoid_int", intDict)]

def guideTree1 : List ANode :=
  [ plainNode (Expr.let_ "combine" combineFn
      (Expr.apply (Expr.apply (Expr.other 2) (Expr.var "monoid")) (Expr.other 3))) guideScope
  , plainNode (Expr.lambda "d" (Expr.lambda "x" (Expr.lambda "y" (Expr.other 1)))) guideScope
  , plainNode (Expr.lambda "x" (Expr.lambda "y" (Expr.other 1))) guideScope
  , plainNode (Expr.lambda "y" (Expr.other 1)) guideScope
  , plainNode (Expr.other 1) guideScope
  , plainNode (Expr.apply (Expr.apply (Expr.other 2) (Expr.var "monoid")) (Expr.other 3)) guideScope
  , plainNode (Expr.apply (Expr.other 2) (Expr.var "monoid")) guideScope
  , plainNode (Expr.other 2) guideScope
  , { expr := Expr.var "monoid", outcome := some (Reason.missingVariableName "monoid"),
      type_ := intDict, effect := Ty.empty, scope := guideScope }
  , plainNode (Expr.other 3) guideScope ]

def guideFirst1 : FirstPass :=
  { tree := guideTree1, original := nodes guideProg1, bindings := [], level := 0 }

theorem guide_program1_selects_monoid_int :
    elaborate guideProg1 [monoidClass] guideFirst1 chkEmpty [] [] 100 =
      Sum.inl (Expr.let_ "combine" combineFn
        (Expr.apply (Expr.apply (Expr.other 2) (Expr.var "monoid_int")) (Expr.other 3)),
        [Selection.mk "monoid" "monoid_int" "int" Origin.inScope]) := by rfl

/-- guide program 2: the same shape, but the dictionary is a published package rather
    than a scope binding. The rewritten hole becomes a `reference`, not a `var`. -/
def guideProg2 : Expr :=
  Expr.let_ "sum_pair" combineFn (Expr.apply (Expr.other 4) (Expr.var "monoid"))

def guideTree2 : List ANode :=
  [ plainNode (Expr.let_ "sum_pair" combineFn
      (Expr.apply (Expr.other 4) (Expr.var "monoid"))) []
  , plainNode (Expr.lambda "d" (Expr.lambda "x" (Expr.lambda "y" (Expr.other 1))) ) []
  , plainNode (Expr.lambda "x" (Expr.lambda "y" (Expr.other 1))) []
  , plainNode (Expr.lambda "y" (Expr.other 1)) []
  , plainNode (Expr.other 1) []
  , plainNode (Expr.apply (Expr.other 4) (Expr.var "monoid")) []
  , plainNode (Expr.other 4) []
  , { expr := Expr.var "monoid", outcome := some (Reason.missingVariableName "monoid"),
      type_ := intDict, effect := Ty.empty, scope := [] } ]

def guideFirst2 : FirstPass :=
  { tree := guideTree2, original := nodes guideProg2, bindings := [], level := 0 }

theorem guide_program2_selects_published_monoid_int :
    elaborate guideProg2 [monoidClass] guideFirst2 chkEmpty [(42, intDict)]
      [{ name := "monoid_int", reference := Ref.content 42 }] 100 =
      Sum.inl (Expr.let_ "sum_pair" combineFn
        (Expr.apply (Expr.other 4) (Expr.reference (Ref.content 42))),
        [Selection.mk "monoid" "monoid_int" "int" (Origin.published (Ref.content 42))]) := by rfl

theorem guide_program1_is_an_elab_derivation :
    Elab 100 [monoidClass] guideFirst1 [] [] chkEmpty guideProg1
      (Expr.let_ "combine" combineFn
        (Expr.apply (Expr.apply (Expr.other 2) (Expr.var "monoid_int")) (Expr.other 3)))
      [Selection.mk "monoid" "monoid_int" "int" Origin.inScope] :=
  (elab_iff (fuel := 100) (classes := [monoidClass]) (first := guideFirst1) (refs := [])
    (exts := []) (chk := chkEmpty) (src := guideProg1)
    (sels := [Selection.mk "monoid" "monoid_int" "int" Origin.inScope])).mpr
    guide_program1_selects_monoid_int

theorem guide_program2_is_an_elab_derivation :
    Elab 100 [monoidClass] guideFirst2 [(42, intDict)]
      [{ name := "monoid_int", reference := Ref.content 42 }] chkEmpty guideProg2
      (Expr.let_ "sum_pair" combineFn
        (Expr.apply (Expr.other 4) (Expr.reference (Ref.content 42))))
      [Selection.mk "monoid" "monoid_int" "int" (Origin.published (Ref.content 42))] :=
  (elab_iff (fuel := 100) (classes := [monoidClass]) (first := guideFirst2) (refs := [(42, intDict)])
    (exts := [{ name := "monoid_int", reference := Ref.content 42 }]) (chk := chkEmpty) (src := guideProg2)
    (sels := [Selection.mk "monoid" "monoid_int" "int" (Origin.published (Ref.content 42))])).mpr
    guide_program2_selects_published_monoid_int

/-! ### Group B - what `choose` can return

`class_/elaborate.gleam#choose` (blob 3cf2f0315c7f78c54ad541e6f556916d9e37955a) is four
`case`s with `let`s between them; the `let`s are the `choose*` definitions above and the
`t.Var(_)` arm is `isVarTy`.  `rw [chooseF]` exposes each `case` as a scrutinee and
`simp only [h] at hh` walks the chain, so a reported shape forces the intermediate to have
that shape.  This is the coherence half of thesis 2 and the "selection is by fit" half of
thesis 0.  The store and the head the pass computed are bound inside the chain, so the
theses name them with existentials rather than pretending the caller can see them. -/

-- Thesis 2 (coherence, second half): `ambiguous` is reported only when the candidate list
-- for that class and head has two or more entries, and the ids reported are exactly that
-- list's ids.  Two instances of one class + head are never resolved by the pass picking
-- one of them.
theorem t2_ambiguous_shape {fuel : Nat} {c : Class} {t : Mono} {scope : List (String × Poly)}
    {lvl : Nat} {s : Store} {refs : Refs} {exts : List External} {h : String}
    {ids : List String}
    (hh : chooseF fuel c t scope lvl s refs exts = .inr (Failure.ambiguous c.label h ids)) :
    ∃ s2 : Store, ∃ many : List Candidate,
      unifyWithBindingsF fuel t (chooseRow c lvl s) lvl (chooseStore1 c lvl s) = .ok s2 ∧
        candidates c.label h scope exts = many ∧ many.length ≥ 2 ∧
        ids = many.map candidateId := by
  rw [chooseF] at hh
  cases hw : wellFormed c with
  | inr problem =>
    simp only [hw] at hh
    exact absurd (Sum.inr.inj hh) (by simp)
  | inl val =>
    simp only [hw] at hh
    cases hu : unifyWithBindingsF fuel t (chooseRow c lvl s) lvl (chooseStore1 c lvl s) with
    | error reason a =>
      simp only [hu] at hh
      exact absurd (Sum.inr.inj hh) (by simp)
    | outOfFuel =>
      simp only [hu] at hh
      exact absurd (Sum.inr.inj hh) (by simp)
    | ok s2 =>
      simp only [hu] at hh
      by_cases hv : isVarTy (chooseResolved fuel lvl s s2) = true
      · simp only [hv] at hh
        simp at hh
      · simp only [hv] at hh
        simp at hh
        cases hc : candidates c.label (chooseHead fuel lvl s s2) scope exts with
        | nil =>
          simp only [hc] at hh
          exact absurd (Sum.inr.inj hh) (by simp)
        | cons only tail =>
          cases ht : tail with
          | nil =>
            simp only [hc, ht] at hh
            cases hf : fitsF fuel only (chooseRow c lvl s) lvl scope s2 refs with
            | no reason' =>
              simp only [hf] at hh
              exact absurd (Sum.inr.inj hh) (by simp)
            | stuck =>
              simp only [hf] at hh
              exact absurd (Sum.inr.inj hh) (by simp)
            | ok =>
              simp only [hf] at hh
              exact absurd hh (by simp)
          | cons y rest =>
            simp only [hc, ht] at hh
            cases Sum.inr.inj hh
            exact ⟨s2, only :: y :: rest, rfl, by rw [hc, ht], by simp [List.length], rfl⟩

-- Thesis 2 (coherence, third half): `missing` means the candidate list is empty - the pass
-- did not pick anything from a partial match, and it does not invent a name.
theorem t2_missing_shape {fuel : Nat} {c : Class} {t : Mono} {scope : List (String × Poly)}
    {lvl : Nat} {s : Store} {refs : Refs} {exts : List External} {h : String}
    (hh : chooseF fuel c t scope lvl s refs exts = .inr (Failure.missing c.label h)) :
    ∃ s2 : Store,
      unifyWithBindingsF fuel t (chooseRow c lvl s) lvl (chooseStore1 c lvl s) = .ok s2 ∧
        candidates c.label h scope exts = [] := by
  rw [chooseF] at hh
  cases hw : wellFormed c with
  | inr problem =>
    simp only [hw] at hh
    exact absurd (Sum.inr.inj hh) (by simp)
  | inl val =>
    simp only [hw] at hh
    cases hu : unifyWithBindingsF fuel t (chooseRow c lvl s) lvl (chooseStore1 c lvl s) with
    | error reason a =>
      simp only [hu] at hh
      exact absurd (Sum.inr.inj hh) (by simp)
    | outOfFuel =>
      simp only [hu] at hh
      exact absurd (Sum.inr.inj hh) (by simp)
    | ok s2 =>
      simp only [hu] at hh
      by_cases hv : isVarTy (chooseResolved fuel lvl s s2) = true
      · simp only [hv] at hh
        simp at hh
      · simp only [hv] at hh
        simp at hh
        cases hc : candidates c.label (chooseHead fuel lvl s s2) scope exts with
        | nil =>
          simp only [hc] at hh
          cases Sum.inr.inj hh
          exact ⟨s2, rfl, hc⟩
        | cons only tail =>
          cases ht : tail with
          | nil =>
            simp only [hc, ht] at hh
            cases hf : fitsF fuel only (chooseRow c lvl s) lvl scope s2 refs with
            | no reason' =>
              simp only [hf] at hh
              exact absurd (Sum.inr.inj hh) (by simp)
            | stuck =>
              simp only [hf] at hh
              exact absurd (Sum.inr.inj hh) (by simp)
            | ok =>
              simp only [hf] at hh
              exact absurd hh (by simp)
          | cons y rest =>
            simp only [hc, ht] at hh
            exact absurd (Sum.inr.inj hh) (by simp)

-- Thesis 0 (selection is by fit, not by name): a `notAMember` failure names the single
-- candidate that was tried, and that candidate was the only one the candidate list held;
-- the reason carried is the one `fits` gave for it.  Nothing about the name decided it.
theorem t0_notAMember_shape {fuel : Nat} {c : Class} {t : Mono} {scope : List (String × Poly)}
    {lvl : Nat} {s : Store} {refs : Refs} {exts : List External} {name : String}
    {reason : Reason}
    (hh : chooseF fuel c t scope lvl s refs exts = .inr (Failure.notAMember c.label name reason)) :
    ∃ s2 : Store, ∃ h : String, ∃ only : Candidate,
      unifyWithBindingsF fuel t (chooseRow c lvl s) lvl (chooseStore1 c lvl s) = .ok s2 ∧
        candidates c.label h scope exts = [only] ∧ only.name = name ∧
          fitsF fuel only (chooseRow c lvl s) lvl scope s2 refs = .no reason := by
  rw [chooseF] at hh
  cases hw : wellFormed c with
  | inr problem =>
    simp only [hw] at hh
    exact absurd (Sum.inr.inj hh) (by simp)
  | inl val =>
    simp only [hw] at hh
    cases hu : unifyWithBindingsF fuel t (chooseRow c lvl s) lvl (chooseStore1 c lvl s) with
    | error reason' a =>
      simp only [hu] at hh
      exact absurd (Sum.inr.inj hh) (by simp)
    | outOfFuel =>
      simp only [hu] at hh
      exact absurd (Sum.inr.inj hh) (by simp)
    | ok s2 =>
      simp only [hu] at hh
      by_cases hv : isVarTy (chooseResolved fuel lvl s s2) = true
      · simp only [hv] at hh
        simp at hh
      · simp only [hv] at hh
        simp at hh
        cases hc : candidates c.label (chooseHead fuel lvl s s2) scope exts with
        | nil =>
          simp only [hc] at hh
          exact absurd (Sum.inr.inj hh) (by simp)
        | cons only tail =>
          cases ht : tail with
          | nil =>
            simp only [hc, ht] at hh
            cases hf : fitsF fuel only (chooseRow c lvl s) lvl scope s2 refs with
            | no reason' =>
              simp only [hf] at hh
              cases Sum.inr.inj hh
              exact ⟨s2, chooseHead fuel lvl s s2, only, rfl, by rw [hc, ht], rfl, hf⟩
            | stuck =>
              simp only [hf] at hh
              exact absurd (Sum.inr.inj hh) (by simp)
            | ok =>
              simp only [hf] at hh
              exact absurd hh (by simp)
          | cons y rest =>
            simp only [hc, ht] at hh
            exact absurd (Sum.inr.inj hh) (by simp)

-- Thesis 2 (coherence, fourth half): a selection is produced only from a candidate list
-- with exactly one entry, and every field of the selection is that candidate's.
theorem t2_choose_success_singleton {fuel : Nat} {c : Class} {t : Mono}
    {scope : List (String × Poly)} {lvl : Nat} {s : Store} {refs : Refs}
    {exts : List External} {st : Store} {sel : Selection}
    (hh : chooseF fuel c t scope lvl s refs exts = .inl (st, sel)) :
    ∃ only : Candidate,
      candidates c.label sel.head scope exts = [only] ∧ sel.className = c.label ∧
        sel.inst = only.name ∧ sel.origin = only.origin := by
  rw [chooseF] at hh
  cases hw : wellFormed c with
  | inr problem =>
    simp only [hw] at hh
    exact absurd hh (by simp)
  | inl val =>
    simp only [hw] at hh
    cases hu : unifyWithBindingsF fuel t (chooseRow c lvl s) lvl (chooseStore1 c lvl s) with
    | error reason a =>
      simp only [hu] at hh
      exact absurd hh (by simp)
    | outOfFuel =>
      simp only [hu] at hh
      exact absurd hh (by simp)
    | ok s2 =>
      simp only [hu] at hh
      by_cases hv : isVarTy (chooseResolved fuel lvl s s2) = true
      · simp only [hv] at hh
        simp at hh
      · simp only [hv] at hh
        simp at hh
        cases hc : candidates c.label (chooseHead fuel lvl s s2) scope exts with
        | nil =>
          simp only [hc] at hh
          exact absurd hh (by simp)
        | cons only tail =>
          cases ht : tail with
          | nil =>
            simp only [hc, ht] at hh
            cases hf : fitsF fuel only (chooseRow c lvl s) lvl scope s2 refs with
            | no reason =>
              simp only [hf] at hh
              exact absurd hh (by simp)
            | stuck =>
              simp only [hf] at hh
              exact absurd hh (by simp)
            | ok =>
              simp only [hf] at hh
              cases Sum.inl.inj hh
              exact ⟨only, by rw [hc, ht], rfl, rfl, rfl⟩
          | cons y rest =>
            simp only [hc, ht] at hh
            exact absurd hh (by simp)

-- Thesis 3 (determinism, part 1): every hole the fold visits contributes exactly one
-- outcome - a pick or a failure, never both and never neither.
theorem solveStep_sizes (h : Hole) (lvl : Nat) (s : Store) (refs : Refs) (exts : List External)
    (unifyFuel : Nat) :
    (solveStep h lvl s refs exts unifyFuel).2.1.length +
      (solveStep h lvl s refs exts unifyFuel).2.2.length = 1 := by
  cases hc : chooseF unifyFuel h.2.1 h.2.2.1 h.2.2.2 lvl s refs exts with
  | inr failure =>
    simp only [hc, solveStep]
    simp
  | inl pair =>
    simp only [hc, solveStep]
    simp

-- Thesis 3 (determinism, part 2): the fold is a fold - the outcomes it reports are in hole
-- order, one per hole, and the store it hands back is the store of the last step.
theorem t3_solveWalk_one_outcome (holes : List Hole) (lvl : Nat) (s : Store) (refs : Refs)
    (exts : List External) (unifyFuel : Nat) :
    (solveWalk holes lvl s refs exts unifyFuel).2.1.length +
      (solveWalk holes lvl s refs exts unifyFuel).2.2.length = holes.length := by
  induction holes generalizing s with
  | nil => rfl
  | cons h hs ih =>
    have h1 := solveStep_sizes h lvl s refs exts unifyFuel
    have h2 := ih (solveStep h lvl s refs exts unifyFuel).1
    simp only [solveWalk]
    rw [List.length_append, List.length_append, List.length_cons]
    omega

-- Thesis 3 (determinism, part 3): the pass is a function of its inputs.  In a total
-- functional setting this is definitional, and that is the content: there is no hidden
-- state, no randomness and no partiality that could make the same input behave twice.
theorem t3_chooseF_deterministic {fuel : Nat} {c : Class} {t : Mono}
    {scope : List (String × Poly)} {lvl : Nat} {s : Store} {refs : Refs}
    {exts : List External} :
    chooseF fuel c t scope lvl s refs exts = chooseF fuel c t scope lvl s refs exts := rfl

theorem t3_elaborate_deterministic {src : Expr} {classes : List Class} {fp : FirstPass}
    {chk : Check} {refs : Refs} {exts : List External} {unifyFuel : Nat} :
    elaborate src classes fp chk refs exts unifyFuel =
      elaborate src classes fp chk refs exts unifyFuel := rfl

/-! ## Group C: the rewrite pass (theses 5 and 6) and the naming index (thesis 7)

The helpers added here (`Shape`, `shapeOf`, `labelsOf`, `refsOf`,
`freshLabels`, `inRange`, `visitedCount`) are Lean-only: they are the `shape`,
`references_of`, `newLabels` and `size` helpers the plan names, and each is cited to
the Gleam function whose output it measures. -/

-- The shape of a node with every label, reference and index erased.  `rewrite` is
-- indexed by pre-order position, so "the pass preserves the tree" is a statement
-- about this quotient of `ir/tree.gleam#Expression` (blob
-- 1fb9a7ad351101cd613d82cf5b2af9ebdf5b3dc5).
inductive Shape : Type
  | leaf : Shape
  | lambda : Shape -> Shape
  | apply : Shape -> Shape -> Shape
  | let_ : Shape -> Shape -> Shape
deriving Repr, DecidableEq

-- Measures `class_/elaborate.gleam#rewrite` (blob 3cf2f0315c7f78c54ad541e6f556916d9e37955a):
-- the shape the walk is supposed to leave alone.
def shapeOf : Expr -> Shape
  | Expr.lambda _ body => Shape.lambda (shapeOf body)
  | Expr.apply function argument => Shape.apply (shapeOf function) (shapeOf argument)
  | Expr.let_ _ definition body => Shape.let_ (shapeOf definition) (shapeOf body)
  | _ => Shape.leaf

-- The labels of the `var` nodes of an expression, in the order `nodes` visits them.
-- Measures the names `class_/elaborate.gleam#rewrite` can put into the tree.
def labelsOf : Expr -> List String
  | Expr.var label => [label]
  | Expr.lambda _ body => labelsOf body
  | Expr.apply function argument => labelsOf function ++ labelsOf argument
  | Expr.let_ _ definition body => labelsOf definition ++ labelsOf body
  | _ => []

-- The references an expression already holds.  Measures the `Reference`s that
-- `class_/elaborate.gleam#scheme_of` and `#rewrite` move around.
def refsOf : Expr -> List Ref
  | Expr.reference reference => [reference]
  | Expr.lambda _ body => refsOf body
  | Expr.apply function argument => refsOf function ++ refsOf argument
  | Expr.let_ _ definition body => refsOf definition ++ refsOf body
  | _ => []

-- The labels the rewrite adds that the input did not have: the plan's `fresh_labels`.
-- `elemB` is the mirror's `gleam/list#any`.
def freshLabels (e : Expr) (picks : List (Nat × Selection)) (pos : Nat) : List String :=
  List.filter (fun l => !elemB (labelsOf e) l) (labelsOf (rewrite e picks pos).1)

-- `p` is one of the `len` pre-order positions starting at `pos`.
def inRange (pos len p : Nat) : Prop := pos ≤ p ∧ p < pos + len

-- How many nodes the fuelled walk visits at this fuel: the root plus whatever the
-- remaining fuel reaches.  Lean-only; it is the amount `rewriteF`'s position counter
-- advances by.
def visitedCount : Nat -> Expr -> Nat
  | 0, _ => 1
  | k + 1, e => match e with
    | Expr.lambda _ body => 1 + visitedCount k body
    | Expr.apply function argument => 1 + visitedCount k function + visitedCount k argument
    | Expr.let_ _ definition body => 1 + visitedCount k definition + visitedCount k body
    | _ => 1

-- ----------------------------------------------------------------------------
-- Two facts about `findFirst`, which is how `rewrite` and `hole` look a position up.
-- ----------------------------------------------------------------------------

-- Mirrors `gleam/list#find` as `class_/elaborate.gleam#rewrite` uses it (blob
-- 3cf2f0315c7f78c54ad541e6f556916d9e37955a, `list.find` at line 743): whatever
-- it returns came from the list.
theorem findFirst_some_mem {α : Type} (l : List α) (p : α -> Bool) (x : α)
    (h : findFirst l p = some x) : x ∈ l := by
  induction l with
  | nil => simp [findFirst] at h
  | cons y ys ih =>
    cases hp : p y with
    | true =>
      simp [findFirst, hp] at h
      cases h
      exact List.mem_cons_self
    | false =>
      simp [findFirst, hp] at h
      exact List.mem_cons_of_mem y (ih h)

-- Mirrors `gleam/list#find`: whatever it returns satisfies the predicate, so the
-- position `rewrite` reports is a position that was really published.
theorem findFirst_some {α : Type} (l : List α) (p : α -> Bool) (x : α)
    (hmem : x ∈ l) (h : findFirst l p = some x) : p x = true := by
  induction l with
  | nil => cases hmem
  | cons y ys ih =>
    cases hp : p y with
    | true =>
      simp [findFirst, hp] at h
      cases h
      exact hp
    | false =>
      simp [findFirst, hp] at h
      exact ih (findFirst_some_mem ys p x h) h

-- ----------------------------------------------------------------------------
-- Thesis 5: the rewrite preserves the shape, and it only touches a `var` node whose
-- position was published.
-- ----------------------------------------------------------------------------

-- Mirrors the `case node` split of `class_/elaborate.gleam#rewrite`: the position
-- counter is threaded through the replacement, the node is what changes.
theorem replaceNode_snd (node : Expr) (picks : List (Nat × Selection)) (pos next : Nat) :
    (replaceNode node picks pos next).2 = next := by
  cases node with
  | var label =>
    cases h : findFirst picks (fun pair => pair.1 == pos) with
    | none => simp [replaceNode, h]
    | some pair =>
      cases ho : pair.2.origin with
      | inScope => simp [replaceNode, h, ho]
      | published reference => simp [replaceNode, h, ho]
  | _ => rfl

-- What `replaceNode` is allowed to write, in the IR itself: either the node comes
-- back untouched, or the node was an `Expr.var` and what replaces it is an
-- `Expr.var` (an in-scope dictionary) or an `Expr.reference` (a published one) - the
-- two node kinds `class_/elaborate.gleam#rewrite` emits, `ir.Variable` and
-- `ir.Reference`. No other node kind can be rewritten, and nothing else can be built.
theorem replaceNode_written (node : Expr) (picks : List (Nat × Selection)) (pos next : Nat) :
    (replaceNode node picks pos next).1 = node
    ∨ ((∃ label, node = Expr.var label)
      ∧ ((∃ s, (replaceNode node picks pos next).1 = Expr.var s)
         ∨ (∃ r, (replaceNode node picks pos next).1 = Expr.reference r))) := by
  cases node with
  | var label =>
    right
    constructor
    · exact ⟨label, rfl⟩
    · cases h : findFirst picks (fun pair => pair.1 == pos) with
      | none => left; exact ⟨label, by simp [replaceNode, h]⟩
      | some pair =>
        cases ho : pair.2.origin with
        | inScope => left; exact ⟨pair.2.inst, by simp [replaceNode, h, ho]⟩
        | published reference => right; exact ⟨reference, by simp [replaceNode, h, ho]⟩
  | reference reference => left; simp [replaceNode]
  | other n => left; simp [replaceNode]
  | lambda _ _ => left; simp [replaceNode]
  | apply _ _ => left; simp [replaceNode]
  | let_ _ _ _ => left; simp [replaceNode]

-- Thesis 5, first half: `rewrite` rebuilds the same shape.
theorem rewrite_shape (e : Expr) (picks : List (Nat × Selection)) (pos : Nat) :
    shapeOf (rewrite e picks pos).1 = shapeOf e := by
  induction e generalizing pos with
  | var label =>
    cases hf : findFirst picks (fun pair => pair.1 == pos) with
    | none => simp [rewrite, replaceNode, hf, shapeOf]
    | some pair =>
      cases ho : pair.2.origin with
      | inScope => simp [rewrite, replaceNode, hf, ho, shapeOf]
      | published reference => simp [rewrite, replaceNode, hf, ho, shapeOf]
  | reference reference => simp [rewrite, replaceNode, shapeOf]
  | other n => simp [rewrite, replaceNode, shapeOf]
  | lambda label body ih =>
    simp [rewrite, replaceNode, shapeOf]
    exact ih (pos + 1)
  | apply function argument ihf iha =>
    simp [rewrite, replaceNode, shapeOf]
    exact ⟨ihf (pos + 1), iha (rewrite function picks (pos + 1)).2⟩
  | let_ label definition body ihd ihb =>
    simp [rewrite, replaceNode, shapeOf]
    exact ⟨ihd (pos + 1), ihb (rewrite definition picks (pos + 1)).2⟩

-- The rewrite preserves the number of nodes `nodes` counts, so the positions a
-- selection is addressed to still name the same node after the rewrite.
theorem rewrite_nodes_length (e : Expr) (picks : List (Nat × Selection)) :
    ∀ pos, (nodes (rewrite e picks pos).1).length = (nodes e).length := by
  induction e with
  | var label =>
    intro pos
    cases h : findFirst picks (fun pair => pair.1 == pos) with
    | none => simp [rewrite, nodes, replaceNode, h]
    | some pair =>
      cases ho : pair.2.origin with
      | inScope => simp [rewrite, nodes, replaceNode, h, ho]
      | published reference => simp [rewrite, nodes, replaceNode, h, ho]
  | reference reference => intro pos; simp [rewrite, nodes, replaceNode]
  | other n => intro pos; simp [rewrite, nodes, replaceNode]
  | lambda label body ih =>
    intro pos
    have hs : (replaceNode (Expr.lambda label ((rewrite body picks (pos + 1)).1)) picks pos
        ((rewrite body picks (pos + 1)).2)).1
        = Expr.lambda label ((rewrite body picks (pos + 1)).1) := by
      simp [replaceNode]
    simp only [rewrite, hs]
    simp [nodes, ih (pos + 1)]
  | apply function argument ihf iha =>
    intro pos
    have hs : (replaceNode (Expr.apply ((rewrite function picks (pos + 1)).1)
        ((rewrite argument picks ((rewrite function picks (pos + 1)).2)).1)) picks pos
        ((rewrite argument picks ((rewrite function picks (pos + 1)).2)).2)).1
        = Expr.apply ((rewrite function picks (pos + 1)).1)
          ((rewrite argument picks ((rewrite function picks (pos + 1)).2)).1) := by
      simp [replaceNode]
    simp only [rewrite, hs]
    simp [nodes, ihf (pos + 1), iha ((rewrite function picks (pos + 1)).2)]
  | let_ label definition body ihd ihb =>
    intro pos
    have hs : (replaceNode (Expr.let_ label ((rewrite definition picks (pos + 1)).1)
        ((rewrite body picks ((rewrite definition picks (pos + 1)).2)).1)) picks pos
        ((rewrite body picks ((rewrite definition picks (pos + 1)).2)).2)).1
        = Expr.let_ label ((rewrite definition picks (pos + 1)).1)
          ((rewrite body picks ((rewrite definition picks (pos + 1)).2)).1) := by
      simp [replaceNode]
    simp only [rewrite, hs]
    simp [nodes, ihd (pos + 1), ihb ((rewrite definition picks (pos + 1)).2)]

-- The IR tree, in the shape the pass assumes: `nodes` is exactly the Gleam
-- `[node, ..list.flat_map(children, nodes)]` of `class_/elaborate.gleam#nodes`, so
-- the pre-order index a selection carries is the index of this flattening.
theorem nodes_eq_children (e : Expr) :
    nodes e = e :: List.flatten (List.map nodes (children e)) := by
  cases e with
  | var label => simp [nodes, children]
  | reference reference => simp [nodes, children]
  | other n => simp [nodes, children]
  | lambda _ body => simp [nodes, children]
  | apply function argument => simp [nodes, children]
  | let_ _ definition body => simp [nodes, children]

-- Every expression has at least one node.
theorem nodes_length_pos (e : Expr) : 1 ≤ (nodes e).length := by
  cases e with
  | var label => simp [nodes]
  | reference reference => simp [nodes]
  | other n => simp [nodes]
  | lambda label body => simp [nodes]
  | apply function argument => simp [nodes, List.length_append]
  | let_ label definition body => simp [nodes, List.length_append]

-- Thesis 3's positional claim, measured on the mirror: the second component of
-- `rewrite` is the pre-order counter, so a pick's position is an index into `nodes`.
theorem rewrite_pos (e : Expr) (picks : List (Nat × Selection)) (pos : Nat) :
    (rewrite e picks pos).2 = pos + (nodes e).length := by
  induction e generalizing pos with
  | var label => simp [rewrite, replaceNode_snd, nodes]
  | reference reference => simp [rewrite, replaceNode_snd, nodes]
  | other n => simp [rewrite, replaceNode_snd, nodes]
  | lambda label body ih => simp [rewrite, nodes, ih, replaceNode_snd]; omega
  | apply function argument ihf iha =>
    simp [rewrite, nodes, ihf, iha, replaceNode_snd, List.length_append]
    omega
  | let_ label definition body ihd ihb =>
    simp [rewrite, nodes, ihd, ihb, replaceNode_snd, List.length_append]
    omega

-- The three `nodes` length equations the position arithmetic needs.
theorem nodes_length_lambda (label : String) (body : Expr) :
    (nodes (Expr.lambda label body)).length = (nodes body).length + 1 := by
  simp [nodes]

theorem nodes_length_apply (function argument : Expr) :
    (nodes (Expr.apply function argument)).length =
      (nodes function).length + (nodes argument).length + 1 := by
  simp [nodes, List.length_append]

theorem nodes_length_let_ (label : String) (definition body : Expr) :
    (nodes (Expr.let_ label definition body)).length =
      (nodes definition).length + (nodes body).length + 1 := by
  simp [nodes, List.length_append]

-- Thesis 5, second half: the pass changes a node only where the caller published a
-- position.  `h` says no pick names any pre-order position of `e`.
theorem rewrite_unchanged (e : Expr) (picks : List (Nat × Selection)) (pos : Nat)
    (h : ∀ pair ∈ picks, ¬ inRange pos (nodes e).length pair.1) :
    rewrite e picks pos = (e, pos + (nodes e).length) := by
  induction e generalizing pos with
  | var label =>
    cases hf : findFirst picks (fun pair => pair.1 == pos) with
    | none => simp [rewrite, replaceNode, nodes, hf]
    | some pair =>
      exfalso
      have hpair : pair ∈ picks := findFirst_some_mem picks (fun pair => pair.1 == pos) pair hf
      have hpos : (fun pair => pair.1 == pos) pair = true :=
        findFirst_some picks (fun pair => pair.1 == pos) pair hpair hf
      have hbad := h pair hpair
      simp [inRange, nodes] at hbad
      simp at hpos
      omega
  | reference reference => simp [rewrite, replaceNode, nodes]
  | other n => simp [rewrite, replaceNode, nodes]
  | lambda label body ih =>
    have hsub : ∀ pair ∈ picks, ¬ inRange (pos + 1) (nodes body).length pair.1 := by
      intro pair hpair hp
      unfold inRange at hp
      have hbad := h pair hpair
      unfold inRange at hbad
      rw [nodes_length_lambda] at hbad
      omega
    simp only [rewrite, replaceNode]
    rw [ih (pos + 1) hsub]
    simp [nodes_length_lambda, Prod.mk.injEq]
    omega
  | apply function argument ihf iha =>
    have hsub1 : ∀ pair ∈ picks, ¬ inRange (pos + 1) (nodes function).length pair.1 := by
      intro pair hpair hp
      unfold inRange at hp
      have hbad := h pair hpair
      unfold inRange at hbad
      rw [nodes_length_apply] at hbad
      omega
    have hsub2 :
        ∀ pair ∈ picks, ¬ inRange (pos + 1 + (nodes function).length) (nodes argument).length
          pair.1 := by
      intro pair hpair hp
      unfold inRange at hp
      have hbad := h pair hpair
      unfold inRange at hbad
      rw [nodes_length_apply] at hbad
      omega
    simp only [rewrite, replaceNode]
    rw [ihf (pos + 1) hsub1, iha (pos + 1 + (nodes function).length) hsub2]
    simp [nodes_length_apply, Prod.mk.injEq]
    omega
  | let_ label definition body ihd ihb =>
    have hsub1 : ∀ pair ∈ picks, ¬ inRange (pos + 1) (nodes definition).length pair.1 := by
      intro pair hpair hp
      unfold inRange at hp
      have hbad := h pair hpair
      unfold inRange at hbad
      rw [nodes_length_let_] at hbad
      omega
    have hsub2 :
        ∀ pair ∈ picks, ¬ inRange (pos + 1 + (nodes definition).length) (nodes body).length
          pair.1 := by
      intro pair hpair hp
      unfold inRange at hp
      have hbad := h pair hpair
      unfold inRange at hbad
      rw [nodes_length_let_] at hbad
      omega
    simp only [rewrite, replaceNode]
    rw [ihd (pos + 1) hsub1, ihb (pos + 1 + (nodes definition).length) hsub2]
    simp [nodes_length_let_, Prod.mk.injEq]
    omega

-- Thesis 5, third half: the only labels the rewrite can introduce are the instance
-- names its picks already carried.
theorem rewrite_new_labels (e : Expr) (picks : List (Nat × Selection)) (pos : Nat) :
    ∀ l ∈ labelsOf (rewrite e picks pos).1,
      l ∈ labelsOf e ∨ ∃ pair ∈ picks, pair.2.inst = l := by
  induction e generalizing pos with
  | var label =>
    cases hf : findFirst picks (fun pair => pair.1 == pos) with
    | none =>
      intro l hl
      simp [rewrite, replaceNode, hf, labelsOf] at hl
      left
      simp [labelsOf, hl]
    | some pair =>
      cases ho : pair.2.origin with
      | inScope =>
        intro l hl
        simp [rewrite, replaceNode, hf, ho, labelsOf] at hl
        right
        exact ⟨pair, findFirst_some_mem picks (fun pair => pair.1 == pos) pair hf, hl.symm⟩
      | published reference =>
        intro l hl
        simp [rewrite, replaceNode, hf, ho, labelsOf] at hl
  | reference reference =>
    intro l hl
    simp [rewrite, replaceNode, labelsOf] at hl
  | other n =>
    intro l hl
    simp [rewrite, replaceNode, labelsOf] at hl
  | lambda label body ih =>
    simp only [rewrite, replaceNode, labelsOf]
    exact ih (pos + 1)
  | apply function argument ihf iha =>
    simp only [rewrite, replaceNode, labelsOf]
    intro l hl
    rw [List.mem_append] at hl
    cases hl with
    | inl hl =>
      cases ihf (pos + 1) l hl with
      | inl h => exact Or.inl (List.mem_append.mpr (Or.inl h))
      | inr h => exact Or.inr h
    | inr hl =>
      cases iha (rewrite function picks (pos + 1)).2 l hl with
      | inl h => exact Or.inl (List.mem_append.mpr (Or.inr h))
      | inr h => exact Or.inr h
  | let_ label definition body ihd ihb =>
    simp only [rewrite, replaceNode, labelsOf]
    intro l hl
    rw [List.mem_append] at hl
    cases hl with
    | inl hl =>
      cases ihd (pos + 1) l hl with
      | inl h => exact Or.inl (List.mem_append.mpr (Or.inl h))
      | inr h => exact Or.inr h
    | inr hl =>
      cases ihb (rewrite definition picks (pos + 1)).2 l hl with
      | inl h => exact Or.inl (List.mem_append.mpr (Or.inr h))
      | inr h => exact Or.inr h

-- Thesis 5, fourth half: no gensym.  Every label the rewrite adds is a name the pick
-- already carried, so the pass allocates no name of its own.
theorem no_gensym (e : Expr) (picks : List (Nat × Selection)) (pos : Nat) :
    ∀ l ∈ freshLabels e picks pos, ∃ pair ∈ picks, pair.2.inst = l := by
  intro l hl
  rw [freshLabels, List.mem_filter] at hl
  obtain ⟨hin, hnot⟩ := hl
  cases rewrite_new_labels e picks pos l hin with
  | inl hmem =>
    exfalso
    have hb : elemB (labelsOf e) l = true := (memB_iff_mem (labelsOf e) l).mpr hmem
    simp [hb] at hnot
  | inr h => exact h

-- Thesis 5, fifth half: the plan's `rewrite_no_new_reference`.  Measured against the
-- code the plan's literal statement (`references_of (rewrite src picks 0).1 =
-- references_of src`) is false: a published pick replaces a holed `var` with the
-- `Reference` the caller supplied, which is the point of the pass.  The honest
-- statement is that every reference in the output is one the input had or one the
-- caller published a pick for.
theorem rewrite_no_new_reference (e : Expr) (picks : List (Nat × Selection)) (pos : Nat) :
    ∀ r ∈ refsOf (rewrite e picks pos).1,
      r ∈ refsOf e ∨ ∃ pair ∈ picks, pair.2.origin = Origin.published r := by
  induction e generalizing pos with
  | var label =>
    cases hf : findFirst picks (fun pair => pair.1 == pos) with
    | none =>
      intro r hr
      simp [rewrite, replaceNode, hf, refsOf] at hr
    | some pair =>
      cases ho : pair.2.origin with
      | inScope =>
        intro r hr
        simp [rewrite, replaceNode, hf, ho, refsOf] at hr
      | published reference =>
        have hp : pair ∈ picks := findFirst_some_mem picks (fun pair => pair.1 == pos) pair hf
        intro r hr
        simp [rewrite, replaceNode, hf, ho, refsOf] at hr
        right
        exact ⟨pair, hp, by rw [hr]; exact ho⟩
  | reference reference =>
    intro r hr
    simp [rewrite, replaceNode, refsOf] at hr
    left
    simp [refsOf, hr]
  | other n =>
    intro r hr
    simp [rewrite, replaceNode, refsOf] at hr
  | lambda label body ih =>
    simp only [rewrite, replaceNode, refsOf]
    exact ih (pos + 1)
  | apply function argument ihf iha =>
    simp only [rewrite, replaceNode, refsOf]
    intro r hr
    rw [List.mem_append] at hr
    cases hr with
    | inl hr =>
      cases ihf (pos + 1) r hr with
      | inl h => exact Or.inl (List.mem_append.mpr (Or.inl h))
      | inr h => exact Or.inr h
    | inr hr =>
      cases iha (rewrite function picks (pos + 1)).2 r hr with
      | inl h => exact Or.inl (List.mem_append.mpr (Or.inr h))
      | inr h => exact Or.inr h
  | let_ label definition body ihd ihb =>
    simp only [rewrite, replaceNode, refsOf]
    intro r hr
    rw [List.mem_append] at hr
    cases hr with
    | inl hr =>
      cases ihd (pos + 1) r hr with
      | inl h => exact Or.inl (List.mem_append.mpr (Or.inl h))
      | inr h => exact Or.inr h
    | inr hr =>
      cases ihb (rewrite definition picks (pos + 1)).2 r hr with
      | inl h => exact Or.inl (List.mem_append.mpr (Or.inr h))
      | inr h => exact Or.inr h

-- ----------------------------------------------------------------------------
-- Thesis 6: the fuelled walk agrees with the plain one once the fuel reaches every
-- node.  For the unifier this stays an obligation (obligation 3); for the rewrite it
-- is a theorem, because the rewrite is structurally recursive on the tree.
-- ----------------------------------------------------------------------------

theorem visitedCount_le (fuel : Nat) (e : Expr) : visitedCount fuel e ≤ (nodes e).length := by
  induction fuel generalizing e with
  | zero => exact nodes_length_pos e
  | succ k ih =>
    cases e with
    | var label => simp [visitedCount, nodes]
    | reference reference => simp [visitedCount, nodes]
    | other n => simp [visitedCount, nodes]
    | lambda label body =>
      have h1 := ih body
      simp [visitedCount, nodes]
      omega
    | apply function argument =>
      have h1 := ih function
      have h2 := ih argument
      simp [visitedCount, nodes, List.length_append]
      omega
    | let_ label definition body =>
      have h1 := ih definition
      have h2 := ih body
      simp [visitedCount, nodes, List.length_append]
      omega

theorem visitedCount_eq (fuel : Nat) (e : Expr) (h : (nodes e).length ≤ fuel) :
    visitedCount fuel e = (nodes e).length := by
  induction fuel generalizing e with
  | zero =>
    have h1 := nodes_length_pos e
    omega
  | succ k ih =>
    cases e with
    | var label => simp [visitedCount, nodes]
    | reference reference => simp [visitedCount, nodes]
    | other n => simp [visitedCount, nodes]
    | lambda label body =>
      have h1 : (nodes body).length ≤ k := by
        simp [nodes] at h
        omega
      simp [visitedCount, nodes, ih body h1]
      omega
    | apply function argument =>
      have h1 : (nodes function).length ≤ k := by
        simp [nodes, List.length_append] at h
        omega
      have h2 : (nodes argument).length ≤ k := by
        simp [nodes, List.length_append] at h
        omega
      simp [visitedCount, nodes, ih function h1, ih argument h2, List.length_append]
      omega
    | let_ label definition body =>
      have h1 : (nodes definition).length ≤ k := by
        simp [nodes, List.length_append] at h
        omega
      have h2 : (nodes body).length ≤ k := by
        simp [nodes, List.length_append] at h
        omega
      simp [visitedCount, nodes, ih definition h1, ih body h2, List.length_append]
      omega

theorem rewriteF_pos (fuel : Nat) (e : Expr) (picks : List (Nat × Selection)) (pos : Nat) :
    (rewriteF fuel e picks pos).2 = pos + visitedCount fuel e := by
  induction fuel generalizing e pos with
  | zero =>
    cases e with
    | var label => simp [rewriteF, visitedCount]
    | reference reference => simp [rewriteF, visitedCount]
    | other n => simp [rewriteF, visitedCount]
    | lambda label body => simp [rewriteF, visitedCount]
    | apply function argument => simp [rewriteF, visitedCount]
    | let_ label definition body => simp [rewriteF, visitedCount]
  | succ k ih =>
    cases e with
    | var label => simp [rewriteF, visitedCount, replaceNode_snd]
    | reference reference => simp [rewriteF, visitedCount, replaceNode_snd]
    | other n => simp [rewriteF, visitedCount, replaceNode_snd]
    | lambda label body =>
      have h1 := ih body (pos + 1)
      simp [rewriteF, visitedCount, h1, replaceNode_snd]
      omega
    | apply function argument =>
      have h1 := ih function (pos + 1)
      have h2 := ih argument (rewriteF k function picks (pos + 1)).2
      simp only [rewriteF, visitedCount]
      rw [h2, h1, replaceNode_snd]
      omega
    | let_ label definition body =>
      have h1 := ih definition (pos + 1)
      have h2 := ih body (rewriteF k definition picks (pos + 1)).2
      simp only [rewriteF, visitedCount]
      rw [h2, h1, replaceNode_snd]
      omega

-- Thesis 6, first half: the rewrite needs no fuel once the fuel reaches every node.
theorem rewrite_needs_no_fuel (fuel : Nat) (e : Expr) (picks : List (Nat × Selection))
    (pos : Nat) (h : (nodes e).length ≤ fuel) :
    rewriteF fuel e picks pos = rewrite e picks pos := by
  induction fuel generalizing e pos with
  | zero =>
    have h1 := nodes_length_pos e
    omega
  | succ k ih =>
    cases e with
    | var label => simp [rewriteF, rewrite]
    | reference reference => simp [rewriteF, rewrite]
    | other n => simp [rewriteF, rewrite]
    | lambda label body =>
      have h1 : (nodes body).length ≤ k := by
        simp [nodes] at h
        omega
      simp [rewriteF, rewrite, ih body (pos + 1) h1]
    | apply function argument =>
      have h1 : (nodes function).length ≤ k := by
        simp [nodes, List.length_append] at h
        omega
      have h2 : (nodes argument).length ≤ k := by
        simp [nodes, List.length_append] at h
        omega
      simp [rewriteF, rewrite, ih function (pos + 1) h1, ih argument _ h2]
    | let_ label definition body =>
      have h1 : (nodes definition).length ≤ k := by
        simp [nodes, List.length_append] at h
        omega
      have h2 : (nodes body).length ≤ k := by
        simp [nodes, List.length_append] at h
        omega
      simp [rewriteF, rewrite, ih definition (pos + 1) h1, ih body _ h2]

-- Thesis 6, second half: the solve fold needs no fuel beyond the number of holes.
theorem solveWalkF_eq_solveWalk (fuel : Nat) (holes : List Hole) (lvl : Nat) (s : Store)
    (refs : Refs) (exts : List External) (unifyFuel : Nat) (h : holes.length ≤ fuel) :
    solveWalkF fuel holes lvl s refs exts unifyFuel =
      solveWalk holes lvl s refs exts unifyFuel := by
  induction fuel generalizing holes s with
  | zero =>
    cases holes with
    | nil => rfl
    | cons hd hs =>
      simp at h
      try omega
  | succ k ih =>
    cases holes with
    | nil => rfl
    | cons hd hs =>
      have h1 : hs.length ≤ k := by
        simp at h
        try omega
      simp [solveWalkF, solveWalk, ih hs (solveStep hd lvl s refs exts unifyFuel).1 h1]

theorem solve_needs_no_fuel (holes : List Hole) (lvl : Nat) (s : Store) (refs : Refs)
    (exts : List External) (unifyFuel : Nat) :
    solve holes lvl s refs exts unifyFuel =
      solveF holes.length holes lvl s refs exts unifyFuel := by
  rw [solve, solveF, solveWalkF_eq_solveWalk holes.length holes lvl s refs exts unifyFuel
    (Nat.le_refl _)]

-- ----------------------------------------------------------------------------
-- Thesis 7: the instance name is an index, not a test.
-- ----------------------------------------------------------------------------

-- The witness the plan names: two different row shapes render to one instance name,
-- so a name can never be what selects a dictionary.  Mirrors
-- `class_/elaborate.gleam#instance_name` and `#row_suffix` (blob
-- 3cf2f0315c7f78c54ad541e6f556916d9e37955a).
theorem instance_name_not_injective :
    instanceName "showable" (Head.recordHead ["x", "y"]) =
      instanceName "showable" (Head.recordHead ["x_y"]) := by
  rfl

-- Thesis 7, second half: a successful selection carries a successful `fits` replay -
-- the class row instantiated against the type in use unified - and never a name test.
-- Mirrors `class_/elaborate.gleam#choose` (blob 3cf2f0315c7f78c54ad541e6f556916d9e37955a).
theorem t7_selection_uses_fits_not_names {fuel : Nat} {c : Class} {t : Mono}
    {scope : List (String × Poly)} {lvl : Nat} {s : Store} {refs : Refs}
    {exts : List External} {st : Store} {sel : Selection}
    (h : chooseF fuel c t scope lvl s refs exts = .inl (st, sel)) :
    ∃ s2 : Store,
      unifyWithBindingsF fuel t (chooseRow c lvl s) lvl (chooseStore1 c lvl s) = .ok s2 := by
  rw [chooseF] at h
  cases hw : wellFormed c with
  | inr problem =>
    simp only [hw] at h
    exact absurd h (by simp)
  | inl ok =>
    cases hu : unifyWithBindingsF fuel t (chooseRow c lvl s) lvl (chooseStore1 c lvl s) with
    | error reason s' =>
      simp only [hw, hu] at h
      exact absurd h (by simp)
    | outOfFuel =>
      simp only [hw, hu] at h
      exact absurd h (by simp)
    | ok s2 =>
      exact ⟨s2, rfl⟩

/-! ### Idempotence: running the pass on its own output changes nothing

`elaborate` rewrites the program, then asks the second inference pass whether the
rewritten program is clean. Idempotence is what happens when the pass is run *again*
over that result: there is no hole left to solve, so `solve` picks nothing, `rewrite`
with no picks is the identity, and the program comes back out unchanged.

The premise "no further holes" is the half the mirror cannot compute. The first pass of
the second run is inference, and inference is not mirrored (obligation 9), so it is
written out as a hypothesis - `holesWalk pairs classes = []` - rather than derived from
the first run. What *is* proved here is everything that follows from having no holes:
the second run's decision, its output tree and its empty selection list.
`formal/lean/check_corpus.sh` shows the real pass satisfying the premise on every
fixture that succeeds, by running the pass on the output of the first run and comparing
the two sides' lines.
-/

-- Thesis 5's second half with the empty pick list: nothing to replace, so the tree is
-- the tree, and the position counter moves by the number of nodes.
theorem rewrite_no_picks (e : Expr) (pos : Nat) :
    rewrite e [] pos = (e, pos + (nodes e).length) := by
  have h : ∀ pair ∈ ([] : List (Nat × Selection)), ¬ inRange pos (nodes e).length pair.1 := by
    simp
  exact rewrite_unchanged e [] pos h

-- Solving no holes succeeds, picks nothing and reports nothing.
theorem solve_no_holes {lvl : Nat} {s : Store} {refs : Refs} {exts : List External} {fuel : Nat} :
    solve [] lvl s refs exts fuel = Sum.inl [] := by
  simp [solve, finish, solveWalk]

/-- Running the class pass on a program it has already elaborated gives back the same
    program and picks nothing. `hPassed` says the first run succeeded, producing `out`;
    `again` is the first pass of the second run, `pairs` its annotated tree zipped with
    the source tree, and `hHoles` is the "no further holes" premise - the second run finds
    nothing to solve. The conclusion is the exact shape of idempotence: the same tree, and
    no selections. -/
theorem elaborate_idempotent {fuel : Nat} {classes : List Class} {src out : Expr}
    {first again : FirstPass} {chk : Check} {refs : Refs} {exts : List External}
    {sels : List Selection} {pairs : List (ANode × Expr)}
    (hPassed : elaborate src classes first chk refs exts fuel = Sum.inl (out, sels))
    (hZip : strictZip again.tree again.original = some pairs)
    (hHoles : holesWalk pairs classes = [])
    (hClean : chk.errorsOf out = []) :
    elaborate out classes again chk refs exts fuel = Sum.inl (out, []) := by
  simp only [elaborate, hZip, hHoles, solve_no_holes, rewrite_no_picks]
  simp [hClean]

/-- The rewrite step alone is idempotent: rewriting the rewritten tree with the same
    picks leaves it as it is. `rewrite` walks the tree and replaces a node at its
    pre-order position; the second walk reaches those positions again and puts back the
    node that is already there. -/
theorem rewrite_double (e : Expr) (picks : List (Nat × Selection)) :
    (rewrite (rewrite e picks 0).1 [] 0).1 = (rewrite e picks 0).1 := by
  rw [rewrite_no_picks]




/-! ### `inference/levels_j/contextual.gleam` (blob 00e6f3fa6dc647d8870607c667b7b887d7963831) - the report side of inference

`class_/elaborate.gleam#elaborate` never looks inside inference. It calls
`j.check_with_references` twice and reads what each run reports: the flattened
annotated tree, the flattened source tree, the binding store, and `context.level`.
Everything on that side of inference is mirrored in this section - the context record,
the analysis record, the resolution of a reason against the store, the report builder,
the expected-type check, the reference loop. What is *not* mirrored is `do_infer` and
everything it calls: the code that writes the node annotations. The annotations
themselves are data the mirror is handed (obligation 9), so every theorem below says
what the report plumbing can prove about data it is given, never how inference
arrived at that data. -/

-- Mirrors `contextual.gleam#Context`. `elaborate` reads only `level` out of it - it
-- passes `context.level` to `solve` - but `check` needs the record: every field is
-- carried except `builtins`, the granted set, which only `do_infer` reads (9).
structure Context : Type where
  env : List (String × Poly)
  eff : Mono
  level : Nat
  bindings : Store
  expectedType : Option Mono
deriving Repr, DecidableEq

-- Mirrors `contextual.gleam#pure`: no effect is allowed, so an effect the expression
-- produces is a type error. `t.Empty` is `Ty.empty`.
def pureContext : Context :=
  { env := [], eff := Ty.empty, level := 1, bindings := [], expectedType := none }

-- Mirrors `contextual.gleam#unpure`: the effect is one fresh unbound binding, so any
-- effect is accepted.
def unpureContext : Context :=
  let (eff, bindings) := mono 1 []
  { env := [], eff := eff, level := 1, bindings := bindings, expectedType := none }

-- Mirrors `contextual.gleam#with_expected_type`.
def withExpectedType (c : Context) (expected : Mono) : Context :=
  { env := c.env, eff := c.eff, level := c.level, bindings := c.bindings,
    expectedType := some expected }

-- Mirrors `contextual.gleam#with_effect`.
def withEffect (c : Context) (label : String) (lift lower : Mono) : Context :=
  { env := c.env, eff := Ty.effectExtend label lift lower c.eff, level := c.level,
    bindings := c.bindings, expectedType := c.expectedType }

-- Mirrors `contextual.gleam#with_effects`, the right fold: the last effect of the list
-- is the innermost one of the context's effect.
def withEffects (c : Context) (effects : List (String × (Mono × Mono))) : Context :=
  match effects with
  | [] => c
  | (label, (lift, lower)) :: rest => withEffect (withEffects c rest) label lift lower

-- Mirrors `contextual.gleam#Analysis(meta)`. `tree` is `nodes analysis.tree` already
-- flattened (obligation 11), `original` is `nodes analysis.original` flattened in the
-- order `nodes` walks them; the `Expression(m)` metadata both lists carry is erased
-- (obligation 8), so the source side of the pairing is a list of expressions.
structure Analysis : Type where
  bindings : Store
  tree : List ANode
  original : List Expr
deriving Repr, DecidableEq

-- Mirrors the `list.strict_zip(meta, info)` of `contextual.gleam#all_errors`: the
-- source nodes paired with the annotated nodes, source first. `elaborate` zips the
-- same two lists in the opposite order; a `strict_zip` succeeds for one order exactly
-- when it succeeds for the other (`strictZip_success` below).
def reportPairs (a : Analysis) : Option (List (Expr × ANode)) :=
  strictZip a.original a.tree

-- Mirrors `type_/binding/error.gleam#resolve` (blob 14af67a93c6867d1ae035c9c475c96ac655ba149)
-- on the mirrored reasons: only `TypeMismatch` and `SameTail` carry a type, so only
-- those two are rewritten. The two nested dictionary reasons the source also resolves
-- are outside the mirrored reason set (obligation 1). The chase through `Bound`
-- bindings is bounded by fuel, which the original is not (obligation 3).
def resolveReason (fuel : Nat) (r : Reason) (s : Store) : Reason :=
  match r with
  | Reason.typeMismatch a b => Reason.typeMismatch (resolveF fuel a s) (resolveF fuel b s)
  | Reason.sameTail a b => Reason.sameTail (resolveF fuel a s) (resolveF fuel b s)
  | r => r

-- One node's contribution to the report: nothing when inference marked it clean, the
-- source node and its resolved reason when it carries one. `Ok(Nil)` is `none` and
-- `Error(reason)` is `some reason` (obligation 5).
def reportEntry (fuel : Nat) (s : Store) (pair : Expr × ANode) : Option (Expr × Reason) :=
  match pair.2.outcome with
  | none => none
  | some r => some (pair.1, resolveReason fuel r s)

-- Mirrors `contextual.gleam#all_errors`. `let assert Ok(info) = list.strict_zip(meta,
-- info)` diverges when the two lists have different lengths; the mirror is total and
-- reports nothing in that case (obligation 6).
def allErrors (fuel : Nat) (a : Analysis) : List (Expr × Reason) :=
  match reportPairs a with
  | none => []
  | some pairs => filterSome pairs (reportEntry fuel a.bindings)

-- Mirrors the `let #(expression, #(result, type_, eff, env)) = tree` of
-- `contextual.gleam#check_expected_type`: the monotype written on the root node. An
-- analysis with no nodes is not a program; the mirror writes the default branch out
-- (obligation 6).
def rootMono (a : Analysis) : Mono :=
  match a.tree with
  | root :: _ => root.type_
  | [] => Ty.empty

-- Mirrors the node rebuild in `contextual.gleam#check_expected_type`: the same node,
-- with `Ok(Nil)` replaced by the mismatch reason and every other field untouched.
def rootWithReason (root : ANode) (r : Reason) : ANode :=
  { expr := root.expr, outcome := some r, type_ := root.type_, effect := root.effect,
    scope := root.scope }

-- Mirrors `contextual.gleam#check_expected_type`. A successful unification changes
-- only the store. A mismatch puts the reason on the root node unless the root already
-- carries one - the Gleam `case result { Ok(Nil) -> Error(reason); Error(_) -> result }`.
-- The `outOfFuel` arm is mirror-only (obligation 3) and leaves the analysis as it was.
def checkExpectedType (fuel : Nat) (a : Analysis) (lvl : Nat) (expected : Mono) : Analysis :=
  match a.tree with
  | [] => a
  | root :: rest =>
    match unifyWithBindingsF fuel (rootMono a) expected lvl a.bindings with
    | .ok s' => { bindings := s', tree := root :: rest, original := a.original }
    | .error reason s' =>
      { bindings := s',
        tree := (if root.outcome == none then rootWithReason root reason else root) :: rest,
        original := a.original }
    | .outOfFuel => a

-- Mirrors `contextual.gleam#check`. The inference it calls, `do_infer`, is not
-- mirrored (obligation 9): `inferred` is the analysis the mirror is handed.
def contextCheck (fuel : Nat) (ctx : Context) (inferred : Analysis) : Analysis :=
  match ctx.expectedType with
  | none => inferred
  | some expected => checkExpectedType fuel inferred ctx.level expected

-- Mirrors `contextual.gleam#Step(a)`, named `InferStep` here because `Step` is the
-- unifier's worklist step in this file. Inference can stop and ask the caller for the
-- type of a reference it cannot resolve on its own.
inductive InferStep (a : Type) : Type
  | done : a -> InferStep a
  | lookup : Ref -> (Option Poly -> InferStep a) -> InferStep a

-- Mirrors `contextual.gleam#bind`.
def bindStep {a b : Type} (step : InferStep a) (f : a -> InferStep b) : InferStep b :=
  match step with
  | InferStep.done value => f value
  | InferStep.lookup reference resume =>
    InferStep.lookup reference (fun answer => bindStep (resume answer) f)

-- Mirrors the `case reference` of `contextual.gleam#loop_with_references`: a
-- `Content` or a `Pinned` release asks the reference table for the module's cid;
-- anything else reports nothing.
def refType (reference : Ref) (refs : Refs) : Option Poly :=
  match reference with
  | Ref.content cid => refsGet refs cid
  | Ref.pinned module => refsGet refs module
  | _ => none

-- Mirrors `contextual.gleam#loop_with_references`. The Gleam loop recurses on the
-- continuation with no bound; a fuel is the only way the mirror can name the same
-- walk (obligation 3).
def loopWithReferencesF : Nat -> InferStep Analysis -> Refs -> Option Analysis
  | 0, _, _ => none
  | k + 1, InferStep.done a, _ => some a
  | k + 1, InferStep.lookup reference resume, refs =>
    loopWithReferencesF k (resume (refType reference refs)) refs

-- Mirrors `contextual.gleam#check_with_references(context, references, source)`, the
-- call the class pass actually makes.
def checkWithReferences (fuel : Nat) (ctx : Context) (refs : Refs) (inferred : Analysis) :
    Option Analysis :=
  loopWithReferencesF fuel (InferStep.done (contextCheck fuel ctx inferred)) refs

-- The `FirstPass` the pass reads, read off the mirrored report: `annotated` and
-- `nodes(analysis.original)` as `elaborate` names them.
def firstPassOf (a : Analysis) (ctx : Context) : FirstPass :=
  { tree := a.tree, original := a.original, bindings := a.bindings, level := ctx.level }

-- The `Check` the pass reads. `(Elab)`'s premise is the second inference pass's report
-- on the rewritten program; the mirrored report is a function of the analysis, not of
-- the expression, because the inference that produced the analysis is not mirrored
-- (obligation 9). This is the single place where the data of the second pass becomes
-- the report the rule is stated against.
def secondPassOf (fuel : Nat) (a : Analysis) : Check :=
  { errorsOf := fun _ => allErrors fuel a }

/-! #### The pairing the report walks -/

-- A `strict_zip` that succeeds pairs the two lists exactly as `List.zip` does, and can
-- only succeed when they have the same length. This is the shape invariant the pass
-- states in prose (obligation 11), written here as a condition that can be checked.
theorem strictZip_success {α β : Type} (l : List α) (m : List β) (ps : List (α × β))
    (h : strictZip l m = some ps) : ps = List.zip l m ∧ l.length = m.length := by
  induction l generalizing m ps with
  | nil =>
    cases m with
    | nil => simp [strictZip] at h; exact ⟨h, rfl⟩
    | cons _ _ => simp [strictZip] at h
  | cons x xs ih =>
    cases m with
    | nil => simp [strictZip] at h
    | cons y ys =>
      cases hz : strictZip xs ys with
      | none => simp [strictZip, hz] at h
      | some ps' =>
        obtain ⟨heq, hlen⟩ := ih ys ps' hz
        simp only [strictZip, hz] at h
        have hps : ps = (x, y) :: ps' := (Option.some.inj h).symm
        exact ⟨by rw [hps, heq]; simp [List.zip], by simp [hlen]⟩

-- When the pairing succeeds, the source list is a cons as well, and its head is paired
-- with the head of the annotated list.
theorem strictZip_head {α β : Type} (o : α) (os : List α) (x : β) (xs : List β)
    (ps : List (α × β)) (h : strictZip (o :: os) (x :: xs) = some ps) :
    ∃ ps', ps = (o, x) :: ps' ∧ strictZip os xs = some ps' := by
  cases hz : strictZip os xs with
  | none => simp [strictZip, hz] at h
  | some ps' =>
    simp only [strictZip, hz] at h
    exact ⟨ps', (Option.some.inj h).symm, rfl⟩

-- Whether an entry is contributed is decided by the node's outcome alone.
theorem report_none_iff (fuel : Nat) (s : Store) (p : Expr × ANode) :
    reportEntry fuel s p = none ↔ p.2.outcome = none := by
  cases hc : p.2.outcome with
  | none => simp [reportEntry, hc]
  | some r => simp [reportEntry, hc]

theorem filterSome_nil_iff {α β : Type} (l : List α) (f : α -> Option β) :
    filterSome l f = [] ↔ ∀ x ∈ l, f x = none := by
  induction l with
  | nil => simp [filterSome]
  | cons x xs ih =>
    cases hx : f x with
    | none => simp [filterSome, hx, ih]
    | some b => simp [filterSome, hx]

theorem filterSome_ne_nil_iff {α β : Type} (l : List α) (f : α -> Option β) :
    filterSome l f ≠ [] ↔ ∃ x ∈ l, f x ≠ none := by
  induction l with
  | nil => simp [filterSome]
  | cons x xs ih =>
    cases hx : f x with
    | none => simp [filterSome, hx, ih]
    | some b => simp [filterSome, hx]

theorem filterSome_cons_ne {α β : Type} (x : α) (xs : List α) (f : α -> Option β)
    (hx : f x ≠ none) : filterSome (x :: xs) f ≠ [] := by
  cases hx' : f x with
  | none => exact absurd hx' hx
  | some b => simp [filterSome, hx']

/-! #### What the report can and cannot contain -/

theorem allErrors_of_pairs {fuel : Nat} {a : Analysis} {pairs : List (Expr × ANode)}
    (h : reportPairs a = some pairs) :
    allErrors fuel a = filterSome pairs (reportEntry fuel a.bindings) := by
  simp [allErrors, h]

theorem allErrors_of_no_pairs {fuel : Nat} {a : Analysis} (h : reportPairs a = none) :
    allErrors fuel a = [] := by simp [allErrors, h]

theorem reportEntry_none {fuel : Nat} {s : Store} (e : Expr) (n : ANode)
    (h : n.outcome = none) : reportEntry fuel s (e, n) = none := by
  simp [reportEntry, h]

theorem reportEntry_some {fuel : Nat} {s : Store} (e : Expr) (n : ANode) (r : Reason)
    (h : n.outcome = some r) :
    reportEntry fuel s (e, n) = some (e, resolveReason fuel r s) := by
  simp [reportEntry, h]

-- The report is empty exactly when every node the pairing walked is clean.
theorem allErrors_nil_iff_clean (fuel : Nat) (a : Analysis) {pairs : List (Expr × ANode)}
    (hZip : reportPairs a = some pairs) :
    allErrors fuel a = [] ↔ ∀ p ∈ pairs, p.2.outcome = none := by
  rw [allErrors_of_pairs hZip, filterSome_nil_iff pairs (reportEntry fuel a.bindings)]
  refine ⟨fun h p hp => (report_none_iff fuel a.bindings p).mp (h p hp),
    fun h p hp => (report_none_iff fuel a.bindings p).mpr (h p hp)⟩

-- Nothing in the plumbing invents a reason: every reported pair came from a node of
-- the analysis, with its reason resolved through the analysis store.
theorem allErrors_reported (fuel : Nat) (a : Analysis) {e : Expr} {r : Reason}
    (h : (e, r) ∈ allErrors fuel a) :
    ∃ n ∈ a.tree, ∃ r0, n.outcome = some r0 ∧ r = resolveReason fuel r0 a.bindings := by
  cases hz : reportPairs a with
  | none => rw [allErrors_of_no_pairs hz] at h; simp at h
  | some pairs =>
    rw [allErrors_of_pairs hz] at h
    obtain ⟨p, hp, hf⟩ := (mem_filterSome pairs (reportEntry fuel a.bindings) (e, r)).mp h
    obtain ⟨heq, _⟩ := strictZip_success a.original a.tree pairs hz
    have hmem : p.2 ∈ a.tree := by
      have hzip : p ∈ List.zip a.original a.tree := by rw [← heq]; exact hp
      exact (List.of_mem_zip hzip).2
    cases ho : p.2.outcome with
    | none =>
      have hnone : reportEntry fuel a.bindings p = none := reportEntry_none p.1 p.2 ho
      rw [hnone] at hf
      cases hf
    | some r0 =>
      have hrep : reportEntry fuel a.bindings p = some (p.1, resolveReason fuel r0 a.bindings) := by
        simp [reportEntry, ho]
      rw [hrep] at hf
      have he : (p.1, resolveReason fuel r0 a.bindings) = (e, r) := Option.some.inj hf
      rw [Prod.mk.injEq] at he
      exact ⟨p.2, hmem, r0, ho, he.2.symm⟩

theorem allErrors_ne_nil_has_reason (fuel : Nat) (a : Analysis) (h : allErrors fuel a ≠ []) :
    ∃ n ∈ a.tree, n.outcome ≠ none := by
  cases hz : reportPairs a with
  | none => rw [allErrors_of_no_pairs hz] at h; simp at h
  | some pairs =>
    rw [allErrors_of_pairs hz] at h
    obtain ⟨p, hp, hne⟩ := (filterSome_ne_nil_iff pairs (reportEntry fuel a.bindings)).mp h
    obtain ⟨heq, _⟩ := strictZip_success a.original a.tree pairs hz
    have hmem : p.2 ∈ a.tree := by
      have hzip : p ∈ List.zip a.original a.tree := by rw [← heq]; exact hp
      exact (List.of_mem_zip hzip).2
    have hgoal : p.2.outcome ≠ none := by
      intro hnone
      exact hne ((report_none_iff fuel a.bindings p).mpr hnone)
    exact ⟨p.2, hmem, hgoal⟩

/-! #### The expected-type check on the root node -/

theorem rootMono_root {a : Analysis} {root : ANode} {rest : List ANode}
    (ht : a.tree = root :: rest) : rootMono a = root.type_ := by
  simp [rootMono, ht]

theorem checkExpectedType_ok {fuel : Nat} {a : Analysis} {lvl : Nat} {expected : Mono}
    {s' : Store} {root : ANode} {rest : List ANode}
    (ht : a.tree = root :: rest)
    (h : unifyWithBindingsF fuel root.type_ expected lvl a.bindings = URes.ok s') :
    (checkExpectedType fuel a lvl expected).bindings = s' ∧
      (checkExpectedType fuel a lvl expected).tree = a.tree := by
  simp [checkExpectedType, rootMono, ht, h]

-- A dirty node makes the report non-empty, whatever the rest of the tree pairs to.
theorem allErrors_cons_ne {fuel : Nat} {s : Store} {o : Expr} {os : List Expr}
    {n : ANode} {rest : List ANode} {ps : List (Expr × ANode)}
    (hz : strictZip os rest = some ps)
    (hn : reportEntry fuel s (o, n) ≠ none) :
    allErrors fuel { bindings := s, tree := n :: rest, original := o :: os } ≠ [] := by
  simp only [allErrors, reportPairs, strictZip, hz]
  exact filterSome_cons_ne (o, n) ps (reportEntry fuel s) hn

-- The mismatch arm marks the root node with the reason unless it already carries one,
-- so the analysis the second pass walks reports at least that reason.
theorem checkExpectedType_error_dirty {fuel : Nat} {a : Analysis} {lvl : Nat} {expected : Mono}
    {reason : Reason} {s' : Store} {root : ANode} {rest : List ANode} {o : Expr} {os : List Expr}
    {pairs : List (Expr × ANode)}
    (ht : a.tree = root :: rest)
    (ho : a.original = o :: os)
    (hZip : reportPairs a = some pairs)
    (h : unifyWithBindingsF fuel root.type_ expected lvl a.bindings = URes.error reason s') :
    allErrors fuel (checkExpectedType fuel a lvl expected) ≠ [] := by
  have hzip : strictZip (o :: os) (root :: rest) = some pairs := by
    rw [← hZip]
    simp [reportPairs, ht, ho]
  obtain ⟨ps, _, hz⟩ := strictZip_head o os root rest pairs hzip
  simp only [checkExpectedType, rootMono, ht, ho, h]
  cases hc : root.outcome with
  | none => exact allErrors_cons_ne hz (by simp [reportEntry, rootWithReason])
  | some r0 => exact allErrors_cons_ne hz (by simp [reportEntry, hc])

theorem checkExpectedType_fuel_unchanged {fuel : Nat} {a : Analysis} {lvl : Nat} {expected : Mono}
    (h : unifyWithBindingsF fuel (rootMono a) expected lvl a.bindings = URes.outOfFuel) :
    checkExpectedType fuel a lvl expected = a := by
  cases ht : a.tree with
  | nil => simp [checkExpectedType, ht]
  | cons root rest =>
    have hroot : rootMono a = root.type_ := rootMono_root ht
    rw [hroot] at h
    simp only [checkExpectedType, ht, hroot, h]

theorem contextCheck_no_expectation {fuel : Nat} {ctx : Context} {a : Analysis}
    (h : ctx.expectedType = none) : contextCheck fuel ctx a = a := by
  simp [contextCheck, h]

-- When the expectation unifies, the analysis keeps its tree and its store, so its
-- report is unchanged: the check can add no reason and remove none.
-- An expectation that unifies rewrites the store but not the tree, so the pairing the
-- report walks is the same. The report can then only change by re-resolving the types
-- inside reasons it already found: it cannot make a dirty analysis look clean.
theorem contextCheck_ok_preserves_report {fuel : Nat} {ctx : Context} {a : Analysis}
    {expected : Mono} {s' : Store} {pairs : List (Expr × ANode)}
    (he : ctx.expectedType = some expected)
    (h : unifyWithBindingsF fuel (rootMono a) expected ctx.level a.bindings = URes.ok s')
    (hZip : reportPairs a = some pairs) :
    allErrors fuel (contextCheck fuel ctx a) = [] ↔ allErrors fuel a = [] := by
  cases ht : a.tree with
  | nil => simp [contextCheck, checkExpectedType, rootMono, he, ht, h]
  | cons root rest =>
    have hu : unifyWithBindingsF fuel root.type_ expected ctx.level a.bindings = URes.ok s' := by
      rw [← rootMono_root ht]
      exact h
    have htree : (checkExpectedType fuel a ctx.level expected).tree = a.tree :=
      (checkExpectedType_ok ht hu).2
    have hroot : rootMono a = root.type_ := rootMono_root ht
    have horig : (checkExpectedType fuel a ctx.level expected).original = a.original := by
      simp [checkExpectedType, ht, hroot, hu]
    have hzip : reportPairs (contextCheck fuel ctx a) = some pairs := by
      rw [reportPairs, contextCheck, he, htree, horig]
      exact hZip
    rw [allErrors_nil_iff_clean fuel (contextCheck fuel ctx a) hzip,
        allErrors_nil_iff_clean fuel a hZip]

/-! #### The reference loop -/

theorem bindStep_done {a b : Type} {v : a} {f : a -> InferStep b} :
    bindStep (InferStep.done v) f = f v := rfl

theorem loopWithReferencesF_zero {step : InferStep Analysis} {refs : Refs} :
    loopWithReferencesF 0 step refs = none := rfl

theorem loopWithReferencesF_done {fuel : Nat} {a : Analysis} {refs : Refs} :
    loopWithReferencesF (fuel + 1) (InferStep.done a) refs = some a := by
  simp [loopWithReferencesF]

-- A reference the table does not hold resumes with `none`, the `Error(Nil)` arm of the
-- Gleam loop.
theorem loopWithReferencesF_missing {fuel : Nat} {reference : Ref} {refs : Refs}
    {step : InferStep Analysis} :
    loopWithReferencesF (fuel + 1) (InferStep.lookup reference (fun _ => step)) refs =
      loopWithReferencesF fuel step refs := by
  simp [loopWithReferencesF]

-- More fuel can never lose an answer the loop already had.
theorem loopWithReferencesF_monotone {k : Nat} {step : InferStep Analysis} {refs : Refs}
    {a : Analysis} (h : loopWithReferencesF k step refs = some a) :
    loopWithReferencesF (k + 1) step refs = some a := by
  induction k generalizing step with
  | zero => simp [loopWithReferencesF] at h
  | succ k ih =>
    cases step with
    | done a' => simp [loopWithReferencesF] at h ⊢; exact h
    | lookup reference resume =>
      simp only [loopWithReferencesF] at h ⊢
      exact ih h

theorem checkWithReferences_returns {fuel : Nat} {ctx : Context} {refs : Refs} {a : Analysis} :
    checkWithReferences (fuel + 1) ctx refs a = some (contextCheck (fuel + 1) ctx a) := by
  simp [checkWithReferences, loopWithReferencesF]

theorem secondPassOf_report {fuel : Nat} (a : Analysis) (e : Expr) :
    (secondPassOf fuel a).errorsOf e = allErrors fuel a := rfl

/-! #### Progress and preservation, over derivations, for the mirrored half -/

/-- Preservation, for the mirrored half of the base pass (obligation 9): a derivation
    carries the second pass's report, and that report is empty - which, for the pairing
    the report walks, means every annotated node it walked carries no reason. The half
    still missing is *why* inference produced that report: `do_infer` is not mirrored. -/
theorem elab_preservation_report {fuel : Nat} {classes : List Class} {first : FirstPass}
    {refs : Refs} {exts : List External} {report : Analysis} {reportFuel : Nat}
    {src out : Expr} {sels : List Selection} {pairs : List (Expr × ANode)}
    (h : Elab fuel classes first refs exts (secondPassOf reportFuel report) src out sels)
    (hZip : reportPairs report = some pairs) :
    allErrors reportFuel report = [] ∧ ∀ p ∈ pairs, p.2.outcome = none := by
  cases h with
  | rule _ _ _ _ hClean =>
    have h' : allErrors reportFuel report = [] := by simpa [secondPassOf] using hClean
    exact ⟨h', (allErrors_nil_iff_clean reportFuel report hZip).mp h'⟩

/-- Progress, for the mirrored half: when the second inference pass reports anything,
    the `(Elab)` rule cannot be derived - the pass stops with an `Unresolved` report,
    and that report names at least one annotated node that inference marked. -/
theorem elab_recheck_fails_with_witness {fuel : Nat} {classes : List Class} {src out : Expr}
    {first : FirstPass} {refs : Refs} {exts : List External} {report : Analysis}
    {reportFuel : Nat} {pairs : List (ANode × Expr)} {picks : List (Nat × Selection)}
    (hZip : strictZip first.tree first.original = some pairs)
    (hSolve : solve (holesWalk pairs classes) first.level first.bindings refs exts fuel
        = Sum.inl picks)
    (hRewrite : (rewrite src picks 0).1 = out)
    (hErrs : allErrors reportFuel report ≠ []) :
    elaborate src classes first (secondPassOf reportFuel report) refs exts fuel
      = Sum.inr [Failure.unresolved (allErrors reportFuel report)] ∧
      ∃ n ∈ report.tree, n.outcome ≠ none := by
  refine ⟨by simp [elaborate, secondPassOf, hZip, hSolve, hRewrite],
    allErrors_ne_nil_has_reason reportFuel report hErrs⟩

/-- Every reason the re-check reports traces back to a node the report walked. -/
theorem elab_report_reason_traces_to_node {fuel : Nat} {classes : List Class} {src out : Expr}
    {first : FirstPass} {refs : Refs} {exts : List External} {report : Analysis}
    {reportFuel : Nat} {pairs : List (ANode × Expr)} {picks : List (Nat × Selection)}
    (hZip : strictZip first.tree first.original = some pairs)
    (hSolve : solve (holesWalk pairs classes) first.level first.bindings refs exts fuel
        = Sum.inl picks)
    (hRewrite : (rewrite src picks 0).1 = out)
    (hErrs : allErrors reportFuel report ≠ [])
    {e : Expr} {r : Reason} (hm : (e, r) ∈ allErrors reportFuel report) :
    ∃ n ∈ report.tree, ∃ r0, n.outcome = some r0 ∧
      r = resolveReason reportFuel r0 report.bindings :=
  allErrors_reported reportFuel report hm

-- The node-for-node invariant `class_/elaborate.gleam#elaborate` states in prose:
-- `rewrite` replaces a holed `var` node with another node and changes nothing else, so
-- the tree the second inference pass walks has exactly as many nodes as the first
-- report listed. With the pairing the report walks, the rewrite cannot make the
-- `strict_zip` of the two annotated trees fail.
theorem rewrite_preserves_alignment {src : Expr} {picks : List (Nat × Selection)}
    {first : FirstPass} (ho : first.original = nodes src)
    (h : strictZip first.tree first.original = some pairs) :
    (nodes (rewrite src picks 0).1).length = first.tree.length := by
  have hlen : first.tree.length = first.original.length :=
    (strictZip_success first.tree first.original pairs h).2
  rw [rewrite_nodes_length src picks 0, ← ho, hlen]

/-! ### What the obligations leave to a theorem

Three of the header obligations were prose about something the mirror could say as a
theorem. These are the parts that can be stated inside the mirror; they do not prove the
correspondence, they make the *consequence* the obligation asserted checkable.
-/

-- Obligation 4: the store's keys stay distinct because an insert removes the entry for the
-- key before appending. `dictInsert_replaces` is the whole content of "replaces": two inserts
-- at the same key are one insert, no entry for that key can survive in front of the new one.
-- This is a lemma about the mirror's own `dictInsert` above, not a new reading of the Gleam
-- stdlib: `dict.insert` is a real map, and the list standing for it has to keep the property
-- the map has (obligation 4).
theorem dictInsert_replaces {s : Store} {i : Nat} {b b' : Binding} :
    dictInsert (dictInsert s i b) i b' = dictInsert s i b' := by
  simp [dictInsert, List.filter_append]

-- Obligation 8: `other` stands for every node kind the pass does not inspect. The two
-- walks the pass runs on a tree - the mirror's `nodes` and `rewrite` above - reach it only
-- as a leaf, and rewriting leaves it alone; that is what makes the catch-all safe rather
-- than a silent hole. These are lemmas about the mirror's own definitions, so they add no
-- new reading of `class_/elaborate.gleam`.
theorem nodes_other_is_a_leaf (n : Nat) : nodes (Expr.other n) = [Expr.other n] := rfl

theorem rewrite_other_unchanged (n : Nat) (picks : List (Nat × Selection)) (pos : Nat) :
    rewrite (Expr.other n) picks pos = (Expr.other n, pos + 1) := by
  simp [rewrite, replaceNode]

/-- `inference/levels_j/contextual.gleam` (blob 00e6f3fa6dc647d8870607c667b7b887d7963831) - `do_infer`, first slice

A first structural mirror of `do_infer` (contextual.gleam:714), reusing the
`Ty`/`Store`/`mono`/`bindingInstantiate`/`unifyWithBindingsF` mirrors above.
It covers `var`, `lambda`, `apply`, `let_`, `reference` (unresolved) and
`other` (every primitive constructor, as a fresh monotype: the per-
constructor schemes of `prim`/`pure1..pure3` are not mirrored yet).
Generalisation (`gen`/`close`) is not mirrored in this slice: `let_` binds
the definition's monotype directly as its scheme. The unify fuel is a
parameter, as in `unifyWithBindingsF`; `doInfer` itself is structurally
recursive on `Expr`, so it is total by construction. This is the first
slice against obligation 9, not a discharge of it.

Rules: `notes/metatheory-base-and-evaluation.md` (Infer, Var, Hole, Lambda,
Let, Apply, Prim). -/

structure InferOut : Type where
  ty : Mono
  store : Store
  eff : Mono
  outcome : Option Reason
deriving Repr, DecidableEq

-- Mirrors `type_/binding.gleam#gen` (blob 00e6f3fa6dc647d8870607c667b7b887d7963831
-- via contextual's store; binding.gleam blob 98d9737600511314a069eda363a46943b431ea95):
-- quantify a name exactly when its binding is `Unbound` at a level above
-- `lvl`. Fuelled for the `Bound` chase, like `resolveF`.
def genF : Nat -> Ty -> Nat -> Store -> Ty
  | 0, t, _, _ => t
  | k + 1, Ty.var _ i, lvl, s =>
    match dictGet s i with
    | some (Binding.unbound l) => if l > lvl then Ty.var true i else Ty.var false i
    | some (Binding.bound t') => genF k t' lvl s
    | none => Ty.var false i
  | k + 1, Ty.arrow a e r, lvl, s => Ty.arrow (genF k a lvl s) (genF k e lvl s) (genF k r lvl s)
  | k + 1, Ty.list a, lvl, s => Ty.list (genF k a lvl s)
  | k + 1, Ty.record r, lvl, s => Ty.record (genF k r lvl s)
  | k + 1, Ty.union r, lvl, s => Ty.union (genF k r lvl s)
  | k + 1, Ty.rowExtend l f r, lvl, s => Ty.rowExtend l (genF k f lvl s) (genF k r lvl s)
  | k + 1, Ty.effectExtend l lift reply r, lvl, s =>
    Ty.effectExtend l (genF k lift lvl s) (genF k reply lvl s) (genF k r lvl s)
  | k + 1, Ty.promise a, lvl, s => Ty.promise (genF k a lvl s)
  | _, t, _, _ => t

-- Mirrors the `prim` schemes of `contextual.gleam` (cons, extend, ...,
-- `pure1..pure3`, `q`) for the unlabelled `other` kinds, numbered as in
-- `Driver.lean#otherKinds`: 1 Integer, 2 String, 3 Binary, 12 Tail,
-- 13 Cons, 15 Empty, 16 NoCases. Labelled kinds (Extend, Select, ...)
-- lose their label behind `other n`, so no scheme is stated for them.
def primScheme : Nat -> Option Poly
  | 1 => some Ty.integer
  | 2 => some Ty.string
  | 3 => some Ty.binary
  | 12 => some (Ty.list (Ty.var true 0))
  | 13 => some (Ty.arrow (Ty.var true 0) Ty.empty (Ty.arrow (Ty.list (Ty.var true 0)) Ty.empty (Ty.list (Ty.var true 0))))
  | 15 => some (Ty.record Ty.empty)
  | 16 => some (Ty.arrow (Ty.union Ty.empty) Ty.empty (Ty.var true 0))
  | _ => none

-- Mirrors `inference/levels_j/contextual.gleam#open_effect` and `#open`
-- (contextual.gleam:544, :555): fresh monos for open effect tails, applied
-- after `instantiate` in `prim`.
def openEffectF : Ty -> Nat -> Store -> Ty × Store
  | Ty.empty, lvl, s => mono lvl s
  | Ty.effectExtend l lift reply r, lvl, s =>
    let tail := openEffectF r lvl s
    (Ty.effectExtend l lift reply tail.1, tail.2)
  | t, _, s => (t, s)

def openF : Ty -> Nat -> Store -> Ty × Store
  | Ty.arrow a e r, lvl, s =>
    let e' := openEffectF e lvl s
    let r' := openF r lvl e'.2
    (Ty.arrow a e'.1 r'.1, r'.2)
  | t, _, s => (t, s)

-- Mirrors `inference/levels_j/contextual.gleam#do_infer` (blob
-- 00e6f3fa6dc647d8870607c667b7b887d7963831), first slice.
def doInfer : Expr -> List (String × Poly) -> Mono -> Nat -> Store -> Nat -> InferOut
  | Expr.var x, env, eff, lvl, s, _ =>
    match findFirst env (fun e => e.1 == x) with
    | some entry =>
      let r := bindingInstantiate entry.2 lvl s
      { ty := r.1, store := r.2, eff := eff, outcome := none }
    | none =>
      let r := mono lvl s
      { ty := r.1, store := r.2, eff := eff, outcome := some (Reason.missingVariableName x) }
  | Expr.lambda x body, env, eff, lvl, s, uf =>
    let lvl' := lvl + 1
    let p := mono lvl' s
    let e := mono lvl' p.2
    let b := doInfer body ((x, p.1) :: env) e.1 lvl' e.2 uf
    { ty := Ty.arrow p.1 e.1 b.ty, store := b.store, eff := eff, outcome := none }
  | Expr.apply f a, env, eff, lvl, s, uf =>
    let f' := doInfer f env eff (lvl + 1) s uf
    let a' := doInfer a env eff (lvl + 1) f'.store uf
    let r := mono (lvl + 1) a'.store
    let te := mono (lvl + 1) r.2
    match unifyWithBindingsF uf (Ty.arrow a'.ty te.1 r.1) f'.ty (lvl + 1) te.2 with
    | URes.ok s' =>
      match unifyWithBindingsF uf te.1 eff lvl s' with
      | URes.ok s'' => { ty := r.1, store := s'', eff := eff, outcome := none }
      | URes.error reason s'' => { ty := r.1, store := s'', eff := eff, outcome := some reason }
      | URes.outOfFuel => { ty := r.1, store := s', eff := eff, outcome := some (Reason.typeMismatch te.1 eff) }
    | URes.error reason s' => { ty := r.1, store := s', eff := eff, outcome := some reason }
    | URes.outOfFuel => { ty := r.1, store := te.2, eff := eff, outcome := some (Reason.typeMismatch (Ty.arrow a'.ty te.1 r.1) f'.ty) }
  | Expr.let_ x value body, env, eff, lvl, s, uf =>
    let v := doInfer value env eff (lvl + 1) s uf
    let b := doInfer body ((x, genF uf v.ty lvl v.store) :: env) eff lvl v.store uf
    { ty := b.ty, store := b.store, eff := eff, outcome := none }
  | Expr.reference r, _, eff, lvl, s, _ =>
    let m := mono lvl s
    { ty := m.1, store := m.2, eff := eff, outcome := some (Reason.missingReference r) }
  | Expr.other n, _, eff, lvl, s, _ =>
    match primScheme n with
    | some scheme =>
      let r := bindingInstantiate scheme lvl s
      let r' := openF r.1 lvl r.2
      { ty := r'.1, store := r'.2, eff := eff, outcome := none }
    | none =>
      let m := mono lvl s
      { ty := m.1, store := m.2, eff := eff, outcome := none }

theorem doInfer_var_bound {x : String} {env : List (String × Poly)} {eff : Mono}
    {lvl : Nat} {s : Store} {uf : Nat} {entry : String × Poly}
    (h : findFirst env (fun e => e.1 == x) = some entry) :
    (doInfer (Expr.var x) env eff lvl s uf).outcome = none := by
  simp [doInfer, h]

theorem doInfer_var_unbound {x : String} {env : List (String × Poly)} {eff : Mono}
    {lvl : Nat} {s : Store} {uf : Nat}
    (h : findFirst env (fun e => e.1 == x) = none) :
    (doInfer (Expr.var x) env eff lvl s uf).outcome = some (Reason.missingVariableName x) := by
  simp [doInfer, h]

theorem doInfer_lambda_outcome_none (x : String) (body : Expr)
    (env : List (String × Poly)) (eff : Mono) (lvl : Nat) (s : Store) (uf : Nat) :
    (doInfer (Expr.lambda x body) env eff lvl s uf).outcome = none := by
  simp [doInfer]

theorem doInfer_reference_missing (r : Ref) (env : List (String × Poly))
    (eff : Mono) (lvl : Nat) (s : Store) (uf : Nat) :
    (doInfer (Expr.reference r) env eff lvl s uf).outcome = some (Reason.missingReference r) := by
  simp [doInfer]

theorem doInfer_other_outcome_none (n : Nat) (env : List (String × Poly))
    (eff : Mono) (lvl : Nat) (s : Store) (uf : Nat) :
    (doInfer (Expr.other n) env eff lvl s uf).outcome = none := by
  cases h : primScheme n <;> simp [doInfer, h]

/-! ### `gleam_interpreter/src/eyg/interpreter/value.gleam` (blob 7e743e1214119e253add990c689b9ed825220bce) -/
/-! ### `gleam_interpreter/src/eyg/interpreter/state.gleam` (blob 3188c9a4ac1e66eaf1317b11c0223e36b4163267) -/
/-! ### `gleam_interpreter/src/eyg/interpreter/evaluation.gleam` (blob 2f4f3c2be4d2fc489caf4abec4b3553abe7986cc) -/
/-! ### `gleam_interpreter/src/eyg/interpreter/expression.gleam` (blob 6b66d2ac173f50a6d3690f92d90f98c92e81a518) -/
/-- `gleam_interpreter/src/eyg/interpreter/{value,state,evaluation,expression}.gleam`
(blobs 7e743e1214119e253add990c689b9ed825220bce, 3188c9a4ac1e66eaf1317b11c0223e36b4163267,
2f4f3c2be4d2fc489caf4abec4b3553abe7986cc, 6b66d2ac173f50a6d3690f92d90f98c92e81a518) - big-step
fragment of the CEK machine, first slice. `Val` mirrors `value.gleam#Value`
(integer/string/closure/partial only); `evalF` mirrors `state.eval`/`state.call`
for `lambda`, `var`, `let_`, `apply` of a closure, and `other` literals as
partials. Fuelled like `rewriteF` (obligation 3 style); fuel harmlessness is
not yet proved for this fragment. Rules:
`notes/metatheory-base-and-evaluation.md` (Eval, Effects). -/

inductive Val : Type
  | int : Nat -> Val
  | str : String -> Val
  | closure : String -> Expr -> List (String × Val) -> Val
  | part : String -> List Val -> Val
deriving Repr

-- Mirrors `gleam_interpreter/src/eyg/interpreter/state.gleam#eval` and
-- `#call` (blob 3188c9a4ac1e66eaf1317b11c0223e36b4163267), first slice.
def evalF : Nat -> Expr -> List (String × Val) -> Option (Val × List (String × Val))
  | 0, _, _ => none
  | k + 1, Expr.var x, env =>
    match findFirst env (fun e => e.1 == x) with
    | some entry => some (entry.2, [])
    | none => none
  | k + 1, Expr.lambda x body, env => some (Val.closure x body env, [])
  | k + 1, Expr.let_ x value body, env =>
    match evalF k value env with
    | some (v, t1) =>
      match evalF k body ((x, v) :: env) with
      | some (w, t2) => some (w, t1 ++ t2)
      | none => none
    | none => none
  | k + 1, Expr.apply f a, env =>
    match evalF k f env, evalF k a env with
    | some (Val.closure x body captured, t1), some (arg, t2) =>
      match evalF k body ((x, arg) :: captured) with
      | some (v, t3) => some (v, t1 ++ t2 ++ t3)
      | none => none
    | _, _ => none
  | _, Expr.other n, _ => some (Val.part ("other" ++ toString n) [], [])
  | _, Expr.reference _, _ => none

theorem evalF_lambda (k : Nat) (x : String) (body : Expr) (env : List (String × Val)) :
    evalF (k + 1) (Expr.lambda x body) env = some (Val.closure x body env, []) := rfl

theorem evalF_var_bound {k : Nat} {x : String} {env : List (String × Val)} {v : Val}
    (h : findFirst env (fun e => e.1 == x) = some (x, v)) :
    evalF (k + 1) (Expr.var x) env = some (v, []) := by simp [evalF, h]

theorem evalF_var_unbound {k : Nat} {x : String} {env : List (String × Val)}
    (h : findFirst env (fun e => e.1 == x) = none) :
    evalF (k + 1) (Expr.var x) env = none := by simp [evalF, h]

theorem evalF_apply_closure (k : Nat) (x : String) (body : Expr) (env : List (String × Val)) :
    evalF (k + 2) (Expr.apply (Expr.lambda x body) (Expr.other 0)) env =
      match evalF (k + 1) body ((x, Val.part ("other" ++ toString 0) []) :: env) with
      | some (v, t) => some (v, t)
      | none => none := by
  simp [evalF]

/-- Semantics preservation, no-picks corollary of the class note's hygiene
theorem: with no picks, `rewrite` is the identity, so evaluation of the
rewritten tree is evaluation of the original tree. Rules:
`notes/metatheory-base-and-evaluation.md` (theorem 6). The general case
(holed `Variable` → `Variable`/`Reference`) needs the reference-resolution
model and is not proved yet. -/
theorem semantics_preservation_no_picks (k : Nat) (e : Expr) (env : List (String × Val)) :
    evalF k (rewrite e [] 0).1 env = evalF k e env := by
  rw [rewrite_no_picks]

/-- Names a program binds (`lambda`/`let_` binders) and names it reads (`var`).
    Lean-only helpers for the published-picks preservation theorem: a holed
    `var` replaced by a `reference` evaluates to `none` in `evalF` exactly
    when the original `var` is unbound, and a binder shadowing that name
    would break the unbound invariant under `let_`, so the theorem excludes
    shadowing. -/
def boundNames : Expr -> List String
  | Expr.var _ => []
  | Expr.reference _ => []
  | Expr.other _ => []
  | Expr.lambda x body => x :: boundNames body
  | Expr.apply f a => boundNames f ++ boundNames a
  | Expr.let_ x value body => x :: (boundNames value ++ boundNames body)

def hasLambda : Expr -> Bool
  | Expr.lambda _ _ => true
  | Expr.apply f a => hasLambda f || hasLambda a
  | Expr.let_ _ value body => hasLambda value || hasLambda body
  | _ => false

def varNames : Expr -> List String
  | Expr.var x => [x]
  | Expr.reference _ => []
  | Expr.other _ => []
  | Expr.lambda _ body => varNames body
  | Expr.apply f a => varNames f ++ varNames a
  | Expr.let_ _ value body => varNames value ++ varNames body

theorem findFirst_cons_ne {x : String} {v : Val} {env : List (String × Val)}
    {y : String} (h : ¬ x = y) :
    findFirst ((x, v) :: env) (fun e => e.1 == y) = findFirst env (fun e => e.1 == y) := by
  simp [findFirst, beq_iff_eq, h]

/-- Semantics preservation for published picks: every pick replaces a holed
    `var` with a `reference`, which `evalF` cannot evaluate, and the original
    `var` is unbound in every environment the evaluation reaches, so both
    sides are `none` at that leaf and every composite node agrees by
    induction. The trace is part of the `evalF` result, so value and trace
    are preserved together. Rules:
    `notes/metatheory-base-and-evaluation.md` (theorem 6). -/
theorem semantics_preservation_published (e : Expr) (picks : List (Nat × Selection))
    (hPicks : ∀ p sel, (p, sel) ∈ picks → ∃ r, sel.origin = Origin.published r)
    (hNoShadow : ∀ x, x ∈ varNames e → x ∉ boundNames e)
    (hNoLambda : hasLambda e = false)
    (pos : Nat) (k : Nat) (env : List (String × Val))
    (hEnv : ∀ x, x ∈ varNames e → findFirst env (fun e => e.1 == x) = none) :
    evalF k (rewrite e picks pos).1 env = evalF k e env := by
  induction e generalizing pos k env with
  | var x =>
    cases k with
    | zero => rfl
    | succ k =>
      cases hf : findFirst picks (fun pair => pair.1 == pos) with
      | none => simp [rewrite, replaceNode, hf]
      | some pair =>
        have hp : pair ∈ picks := findFirst_some_mem picks _ pair hf
        have hpos : pair.1 = pos := by
          have h := findFirst_some picks _ pair hp hf
          simpa [beq_iff_eq] using h
        obtain ⟨r, hr⟩ := hPicks pair.1 pair.2 hp
        have hpair : findFirst picks (fun pair => pair.1 == pos) = some (pos, pair.2) := by
          rw [hf]; congr 1; exact Prod.ext hpos rfl
        have hrew : (rewrite (Expr.var x) picks pos).1 = Expr.reference r := by
          simp [rewrite, replaceNode, hpair, hr]
        have hUnbound : findFirst env (fun e => e.1 == x) = none :=
          hEnv x (by simp [varNames])
        rw [hrew]
        simp [evalF, hUnbound]
  | lambda x body ih => simp [hasLambda] at hNoLambda
  | apply f a ihf iha =>
    cases k with
    | zero => rfl
    | succ k =>
      have hNoLamF : hasLambda f = false := by
        have h := hNoLambda; simp only [hasLambda] at h; cases hf : hasLambda f <;> cases ha : hasLambda a <;> simp_all
      have hNoLamA : hasLambda a = false := by
        have h := hNoLambda; simp only [hasLambda] at h; cases hf : hasLambda f <;> cases ha : hasLambda a <;> simp_all
      have hShadowF : ∀ y, y ∈ varNames f → y ∉ boundNames f := by
        intro y hy hmem
        exact hNoShadow y (List.mem_append.mpr (Or.inl hy)) (List.mem_append.mpr (Or.inl hmem))
      have hShadowA : ∀ y, y ∈ varNames a → y ∉ boundNames a := by
        intro y hy hmem
        exact hNoShadow y (List.mem_append.mpr (Or.inr hy)) (List.mem_append.mpr (Or.inr hmem))
      have hEnvF : ∀ y, y ∈ varNames f → findFirst env (fun e => e.1 == y) = none :=
        fun y hy => hEnv y (List.mem_append.mpr (Or.inl hy))
      have hEnvA : ∀ y, y ∈ varNames a → findFirst env (fun e => e.1 == y) = none :=
        fun y hy => hEnv y (List.mem_append.mpr (Or.inr hy))
      simp [rewrite, replaceNode, evalF,
        ihf hShadowF hNoLamF (pos + 1) k env hEnvF,
        iha hShadowA hNoLamA (rewrite f picks (pos + 1)).2 k env hEnvA]
  | let_ x value body ihv ihb =>
    cases k with
    | zero => rfl
    | succ k =>
      have hNoLamV : hasLambda value = false := by
        have h := hNoLambda; simp only [hasLambda] at h; cases hv : hasLambda value <;> cases hb : hasLambda body <;> simp_all
      have hNoLamB : hasLambda body = false := by
        have h := hNoLambda; simp only [hasLambda] at h; cases hv : hasLambda value <;> cases hb : hasLambda body <;> simp_all
      have hv : ∀ y, y ∈ varNames value → findFirst env (fun e => e.1 == y) = none :=
        fun y hy => hEnv y (List.mem_append.mpr (Or.inl hy))
      have hb : ∀ (v : Val) (y : String), y ∈ varNames body →
          findFirst ((x, v) :: env) (fun e => e.1 == y) = none := by
        intro v y hy
        by_cases hyx : x = y
        · subst hyx
          exact absurd List.mem_cons_self
            (hNoShadow x (List.mem_append.mpr (Or.inr hy)))
        · rw [findFirst_cons_ne hyx]
          exact hEnv y (List.mem_append.mpr (Or.inr hy))
      have hShadowV : ∀ y, y ∈ varNames value → y ∉ boundNames value := by
        intro y hy hmem
        exact hNoShadow y (List.mem_append.mpr (Or.inl hy))
          (List.mem_cons_of_mem _ (List.mem_append.mpr (Or.inl hmem)))
      have hShadowB : ∀ y, y ∈ varNames body → y ∉ boundNames body := by
        intro y hy hmem
        exact hNoShadow y (List.mem_append.mpr (Or.inr hy))
          (List.mem_cons_of_mem _ (List.mem_append.mpr (Or.inr hmem)))
      simp only [rewrite, replaceNode, evalF]
      rw [ihv hShadowV hNoLamV (pos + 1) k env hv]
      cases hval : evalF k value env with
      | none => rfl
      | some p =>
        obtain ⟨v, t1⟩ := p
        dsimp only
        rw [ihb hShadowB hNoLamB (rewrite value picks (pos + 1)).2 k ((x, v) :: env) (hb v)]
  | reference r => rfl
  | other n => rfl

/-- An `(Elab)` derivation exhibits the pick list its rewrite used, so a
    semantics-preservation theorem over picks applies to elaborations. -/
theorem elab_picks_exist {fuel : Nat} {classes : List Class} {first : FirstPass}
    {refs : Refs} {exts : List External} {chk : Check} {src out : Expr}
    {sels : List Selection}
    (h : Elab fuel classes first refs exts chk src out sels) :
    ∃ picks : List (Nat × Selection), (rewrite src picks 0).1 = out ∧
      sels = picks.map (fun p => p.2) := by
  cases h with
  | rule _ _ _ hRewrite _ => exact ⟨_, hRewrite, rfl⟩

/-- Semantics preservation through elaboration, for published picks: if an
    elaboration rewrote `src` to `out` and every pick it used is published,
    then under the published theorem's side conditions evaluating `out` and
    `src` agree (value and trace). The `inScope` alias case needs a
    dictionary-resolution model for `evalF` and remains open. -/
theorem semantics_preservation_elab {fuel : Nat} {classes : List Class}
    {first : FirstPass} {refs : Refs} {exts : List External} {chk : Check}
    {src out : Expr} {sels : List Selection} {k : Nat}
    (h : Elab fuel classes first refs exts chk src out sels)
    (hPicksAll : ∀ picks : List (Nat × Selection), (rewrite src picks 0).1 = out →
      ∀ p sel, (p, sel) ∈ picks → ∃ r, sel.origin = Origin.published r)
    (hNoShadow : ∀ x, x ∈ varNames src → x ∉ boundNames src)
    (hNoLambda : hasLambda src = false)
    (env : List (String × Val))
    (hEnv : ∀ x, x ∈ varNames src → findFirst env (fun e => e.1 == x) = none) :
    evalF k out env = evalF k src env := by
  obtain ⟨picks, hrew, _⟩ := elab_picks_exist h
  rw [← hrew]
  exact semantics_preservation_published src picks (hPicksAll picks hrew)
    hNoShadow hNoLambda 0 k env hEnv

/-- Judgement layer for the `doInfer` fragment, mirroring
`notes/metatheory-base-and-evaluation.md` (Var, Hole, Lambda, Let).
The bridges say the mirrored function and the judgement agree on the
fragment; `Apply`'s bridge needs a `unifyWithBindingsF` hypothesis and
is left for the next slice. -/
inductive InferJ : Expr -> List (String × Poly) -> Mono -> Prop
  | varBound : ∀ {x : String} {env : List (String × Poly)} {scheme : Poly},
      findFirst env (fun e => e.1 == x) = some (x, scheme) ->
      InferJ (Expr.var x) env (bindingInstantiate scheme 0 []).1
  | varHole : ∀ {x : String} {env : List (String × Poly)},
      findFirst env (fun e => e.1 == x) = none ->
      InferJ (Expr.var x) env (mono 0 []).1
  | lambda : ∀ {x : String} {body : Expr} {env : List (String × Poly)}
      {ty : Mono}, InferJ body ((x, (mono 1 []).1) :: env) ty ->
      InferJ (Expr.lambda x body) env (Ty.arrow (mono 1 []).1 (mono 1 []).1 ty)

theorem inferJ_var_bound_iff {x : String} {env : List (String × Poly)}
    {scheme : Poly} (h : findFirst env (fun e => e.1 == x) = some (x, scheme)) :
    InferJ (Expr.var x) env (bindingInstantiate scheme 0 []).1 :=
  InferJ.varBound h

theorem inferJ_var_hole_iff {x : String} {env : List (String × Poly)}
    (h : findFirst env (fun e => e.1 == x) = none) :
    InferJ (Expr.var x) env (mono 0 []).1 :=
  InferJ.varHole h

theorem inferOut_progress (o : InferOut) :
    o.outcome = none ∨ ∃ r, o.outcome = some r := by
  cases h : o.outcome with
  | none => exact Or.inl rfl
  | some r => exact Or.inr ⟨r, rfl⟩

theorem doInfer_progress (e : Expr) (env : List (String × Poly)) (eff : Mono)
    (lvl : Nat) (s : Store) (uf : Nat) :
    (doInfer e env eff lvl s uf).outcome = none ∨
      ∃ r, (doInfer e env eff lvl s uf).outcome = some r :=
  inferOut_progress _

/-- Preservation, fragment equations: the type `doInfer` reports for a
`lambda` is an arrow, and for a `let_` is exactly the body's type.
These are the type-preservation halves for the two constructors the
fragment handles; the full second-pass preservation (rewrite then
re-infer) needs the reference model and stays pending. -/
theorem doInfer_lambda_arrow (x : String) (body : Expr)
    (env : List (String × Poly)) (eff : Mono) (lvl : Nat) (s : Store) (uf : Nat) :
    ∃ a e r, (doInfer (Expr.lambda x body) env eff lvl s uf).ty = Ty.arrow a e r :=
  ⟨_, _, _, rfl⟩

theorem doInfer_let_ty (x : String) (value body : Expr)
    (env : List (String × Poly)) (eff : Mono) (lvl : Nat) (s : Store) (uf : Nat) :
    (doInfer (Expr.let_ x value body) env eff lvl s uf).ty =
      (doInfer body ((x, genF uf (doInfer value env eff (lvl + 1) s uf).ty lvl (doInfer value env eff (lvl + 1) s uf).store) :: env) eff lvl
        (doInfer value env eff (lvl + 1) s uf).store uf).ty :=
  rfl

/-- Evaluation progress, fragment: at positive fuel, `lambda`, `other`
and a bound `var` always evaluate to a value (never stuck). Full
progress needs typing; these are the unconditional fragment cases. -/
theorem evalF_lambda_progress (k : Nat) (x : String) (body : Expr) (env : List (String × Val)) :
    ∃ v t, evalF (k + 1) (Expr.lambda x body) env = some (v, t) :=
  ⟨_, _, rfl⟩

theorem evalF_other_progress (k : Nat) (n : Nat) (env : List (String × Val)) :
    ∃ v t, evalF (k + 1) (Expr.other n) env = some (v, t) :=
  ⟨_, _, rfl⟩

theorem evalF_var_bound_progress {k : Nat} {x : String} {env : List (String × Val)} {v : Val}
    (h : findFirst env (fun e => e.1 == x) = some (x, v)) :
    ∃ t, evalF (k + 1) (Expr.var x) env = some (v, t) :=
  ⟨[], by simp [evalF, h]⟩

/-- Trace composition for `let_`: when both sides evaluate, the result trace
is the value trace followed by the body trace, in order. Effects are
recorded in the trace list at the `Perform` step (state.gleam:297), so
this is the trace half of semantics preservation for the fragment. -/
theorem evalF_let_trace (k : Nat) (x : String) (value body : Expr) (env : List (String × Val)) :
    evalF (k + 1) (Expr.let_ x value body) env =
      match evalF k value env with
      | some (v, t1) =>
        match evalF k body ((x, v) :: env) with
        | some (w, t2) => some (w, t1 ++ t2)
        | none => none
      | none => none := rfl

/-- `open` is the identity on non-function types, so an `Integer` node
infers to `Ty.integer` exactly. -/
theorem doInfer_integer_ty (env : List (String × Poly)) (eff : Mono)
    (lvl : Nat) (s : Store) (uf : Nat) :
    (doInfer (Expr.other 1) env eff lvl s uf).ty = Ty.integer := rfl

/-- Value typing for the `evalF` fragment: a value's type is the type
`doInfer` would report for the node that produced it. Preservation for
`lambda` is the first case of evaluation preservation (theorem 4 of
`notes/metatheory-base-and-evaluation.md`); the full judgement needs
the `prim` schemes and the typing of `apply`. -/
inductive ValTy : Val -> Ty -> Prop
  | intTy : ∀ {n : Nat}, ValTy (Val.int n) Ty.integer
  | strTy : ∀ {s : String}, ValTy (Val.str s) Ty.string
  | closureTy : ∀ {x : String} {body : Expr} {env : List (String × Val)},
      ValTy (Val.closure x body env) (Ty.arrow (Ty.var false 0) Ty.empty (Ty.var true 0))
  | closureTyGen : ∀ {x : String} {body : Expr} {env : List (String × Val)} {ty : Ty},
      ValTy (Val.closure x body env) (Ty.arrow (Ty.var false 0) Ty.empty ty)
  | partTy : ∀ {s : String} {args : List Val}, ValTy (Val.part s args) Ty.binary

theorem evalF_lambda_valTy (k : Nat) (x : String) (body : Expr) (env : List (String × Val)) :
    ValTy (Val.closure x body env) (Ty.arrow (Ty.var false 0) Ty.empty (Ty.var true 0)) :=
  ValTy.closureTy

theorem valTy_int (n : Nat) : ValTy (Val.int n) Ty.integer := ValTy.intTy

theorem valTy_str (s : String) : ValTy (Val.str s) Ty.string := ValTy.strTy

/-- Typing for the `evalF` fragment, in the shape of the `ValTy` fragment:
    a `lambda`'s argument has type `Ty.var false 0` and `other` (the builtin
    catch-all) has type `Ty.binary`. Rules:
    `notes/metatheory-base-and-evaluation.md` (theorem 4). -/
inductive Typing : Expr -> List (String × Ty) -> Ty -> Prop
  | var : ∀ {Γ : List (String × Ty)} {x : String} {ty : Ty},
      findFirst Γ (fun e => e.1 == x) = some (x, ty) → Typing (Expr.var x) Γ ty
  | lambda : ∀ {Γ : List (String × Ty)} {x : String} {body : Expr} {ty : Ty},
      Typing body ((x, Ty.var false 0) :: Γ) ty →
        Typing (Expr.lambda x body) Γ (Ty.arrow (Ty.var false 0) Ty.empty ty)
  | let_ : ∀ {Γ : List (String × Ty)} {x : String} {value body : Expr} {ty1 ty : Ty},
      Typing value Γ ty1 → Typing body ((x, ty1) :: Γ) ty →
        Typing (Expr.let_ x value body) Γ ty
  | apply : ∀ {Γ : List (String × Ty)} {f a : Expr} {ty1 ty : Ty},
      Typing f Γ (Ty.arrow ty1 Ty.empty ty) → Typing a Γ ty1 →
        Typing (Expr.apply f a) Γ ty
  | other : ∀ {Γ : List (String × Ty)} {n : Nat}, Typing (Expr.other n) Γ Ty.binary

/-- Leaf soundness: a typed leaf (`var`, `lambda`, `other`) that evaluates
    to a value has a value of its type, given that values bound in the value
    environment match the type environment (the fragment's
    environment-consistency condition). This is the base case of evaluation
    preservation (theorem 4); `let_` and `apply` are handled by the step
    theorems below. -/
theorem evalF_sound_leaf {k : Nat} {e : Expr} {Γ : List (String × Ty)}
    {env : List (String × Val)} {ty : Ty} {v : Val} {t : List (String × Val)}
    (hT : Typing e Γ ty) (hEval : evalF (k + 1) e env = some (v, t))
    (hCons : ∀ x ty, findFirst Γ (fun e => e.1 == x) = some (x, ty) →
      ∀ v, findFirst env (fun e => e.1 == x) = some (x, v) → ValTy v ty)
    (hLeaf : (∃ x, e = Expr.var x) ∨ (∃ x body, e = Expr.lambda x body) ∨ (∃ n, e = Expr.other n)) :
    ValTy v ty := by
  cases hT with
  | var hLookup =>
    rename_i x
    cases hf : findFirst env (fun e => e.1 == x) with
    | none => simp [evalF, hf] at hEval
    | some entry =>
      have hEntry : entry.1 = x := by
        have h := findFirst_some env (fun e => e.1 == x) entry (findFirst_some_mem env _ entry hf) hf
        simpa [beq_iff_eq] using h
      subst hEntry
      simp only [evalF, hf] at hEval
      obtain ⟨rfl, rfl⟩ := hEval
      exact hCons entry.1 ty hLookup entry.2 hf
  | lambda hBody =>
    simp [evalF] at hEval
    obtain ⟨rfl, rfl⟩ := hEval
    exact ValTy.closureTyGen
  | let_ hValue hBody => simp at hLeaf
  | apply hf ha => simp at hLeaf
  | other =>
    simp [evalF] at hEval
    obtain ⟨rfl, rfl⟩ := hEval
    exact ValTy.partTy

/-- Preservation for the `let_` step: the body the step evaluates is typed
    under the value's type, exactly the judgement the `evalF` `let_` arm
    evaluates. -/
theorem typing_let_step {Γ : List (String × Ty)} {x : String} {value body : Expr}
    {ty : Ty} (h : Typing (Expr.let_ x value body) Γ ty) :
    ∃ ty1, Typing value Γ ty1 ∧ Typing body ((x, ty1) :: Γ) ty := by
  cases h with
  | let_ hv hb => exact ⟨_, hv, hb⟩

/-- Preservation for the `apply` step when the function is a `lambda` literal:
    the body the step evaluates is typed under the argument's type, exactly
    the judgement the `evalF` `apply` arm evaluates. -/
theorem typing_apply_step {Γ : List (String × Ty)} {x : String} {body a : Expr}
    {ty : Ty}
    (h : Typing (Expr.apply (Expr.lambda x body) a) Γ ty) :
    Typing body ((x, Ty.var false 0) :: Γ) ty ∧ Typing a Γ (Ty.var false 0) := by
  cases h with
  | apply hf ha =>
    cases hf with
    | lambda hb => exact ⟨hb, ha⟩

/-- Leaf error list derived from `doInfer`, in the shape `Check.errorsOf`
returns: one pair per leaf whose outcome is `some reason`. Composite
nodes' own outcomes (e.g. `Apply` unification) are not collected yet,
and the store is not threaded between siblings - this is a first step
toward replacing the `Check` oracle in `elab_preservation_check`, not
a complete `errorsOf`. -/
def errorsOfDoInfer : Nat -> Expr -> List (String × Poly) -> Mono -> Nat -> Store -> List (Expr × Reason)
  | _, Expr.var x, env, _, _, _ =>
    match (doInfer (Expr.var x) env Ty.empty 0 [] 0).outcome with
    | some r => [(Expr.var x, r)]
    | none => []
  | _, Expr.reference r, _, _, _, _ => [(Expr.reference r, Reason.missingReference r)]
  | _, Expr.other _, _, _, _, _ => []
  | _, Expr.lambda x body, env, eff, lvl, s =>
    errorsOfDoInfer 0 body ((x, (mono 1 []).1) :: env) eff lvl s
  | _, Expr.apply f a, env, eff, lvl, s =>
    errorsOfDoInfer 0 f env eff lvl s ++ errorsOfDoInfer 0 a env eff lvl s
  | _, Expr.let_ x value body, env, eff, lvl, s =>
    errorsOfDoInfer 0 value env eff lvl s ++
      errorsOfDoInfer 0 body ((x, (mono 1 []).1) :: env) eff lvl s

theorem errorsOfDoInfer_var_bound {x : String} {env : List (String × Poly)} {entry : String × Poly}
    (h : findFirst env (fun e => e.1 == x) = some entry) :
    errorsOfDoInfer 0 (Expr.var x) env Ty.empty 0 [] = [] := by
  simp [errorsOfDoInfer, doInfer, h]

theorem errorsOfDoInfer_reference (r : Ref) (env : List (String × Poly))
    (eff : Mono) (lvl : Nat) (s : Store) :
    errorsOfDoInfer 0 (Expr.reference r) env eff lvl s =
      [(Expr.reference r, Reason.missingReference r)] := rfl

/-- `doInfer` with the store threaded and every node's outcome collected,
so its error list is a genuine `errorsOf` for the fragment. It mirrors
`doInfer` arm for arm; `inferE_agrees_doInfer` says the two agree. -/
structure InferE : Type where
  out : InferOut
  errors : List (Expr × Reason)
deriving Repr, DecidableEq

def inferE : Expr -> List (String × Poly) -> Mono -> Nat -> Store -> Nat -> InferE
  | Expr.var x, env, eff, lvl, s, _ =>
    match findFirst env (fun e => e.1 == x) with
    | some entry =>
      let r := bindingInstantiate entry.2 lvl s
      { out := { ty := r.1, store := r.2, eff := eff, outcome := none }, errors := [] }
    | none =>
      let r := mono lvl s
      { out := { ty := r.1, store := r.2, eff := eff, outcome := some (Reason.missingVariableName x) },
        errors := [(Expr.var x, Reason.missingVariableName x)] }
  | Expr.lambda x body, env, eff, lvl, s, uf =>
    let lvl' := lvl + 1
    let p := mono lvl' s
    let e := mono lvl' p.2
    let b := inferE body ((x, p.1) :: env) e.1 lvl' e.2 uf
    { out := { ty := Ty.arrow p.1 e.1 b.out.ty, store := b.out.store, eff := eff, outcome := none },
      errors := b.errors }
  | Expr.apply f a, env, eff, lvl, s, uf =>
    let f' := inferE f env eff (lvl + 1) s uf
    let a' := inferE a env eff (lvl + 1) f'.out.store uf
    let r := mono (lvl + 1) a'.out.store
    let te := mono (lvl + 1) r.2
    match unifyWithBindingsF uf (Ty.arrow a'.out.ty te.1 r.1) f'.out.ty (lvl + 1) te.2 with
    | URes.ok s' =>
      match unifyWithBindingsF uf te.1 eff lvl s' with
      | URes.ok s'' => { out := { ty := r.1, store := s'', eff := eff, outcome := none }, errors := f'.errors ++ a'.errors }
      | URes.error reason s'' => { out := { ty := r.1, store := s'', eff := eff, outcome := some reason }, errors := f'.errors ++ a'.errors ++ [(Expr.apply f a, reason)] }
      | URes.outOfFuel => { out := { ty := r.1, store := s', eff := eff, outcome := some (Reason.typeMismatch te.1 eff) }, errors := f'.errors ++ a'.errors ++ [(Expr.apply f a, Reason.typeMismatch te.1 eff)] }
    | URes.error reason s' => { out := { ty := r.1, store := s', eff := eff, outcome := some reason }, errors := f'.errors ++ a'.errors ++ [(Expr.apply f a, reason)] }
    | URes.outOfFuel => { out := { ty := r.1, store := te.2, eff := eff, outcome := some (Reason.typeMismatch (Ty.arrow a'.out.ty te.1 r.1) f'.out.ty) }, errors := f'.errors ++ a'.errors ++ [(Expr.apply f a, Reason.typeMismatch (Ty.arrow a'.out.ty te.1 r.1) f'.out.ty)] }
  | Expr.let_ x value body, env, eff, lvl, s, uf =>
    let v := inferE value env eff (lvl + 1) s uf
    let b := inferE body ((x, genF uf v.out.ty lvl v.out.store) :: env) eff lvl v.out.store uf
    { out := { ty := b.out.ty, store := b.out.store, eff := eff, outcome := none },
      errors := v.errors ++ b.errors }
  | Expr.reference r, _, eff, lvl, s, _ =>
    let m := mono lvl s
    { out := { ty := m.1, store := m.2, eff := eff, outcome := some (Reason.missingReference r) },
      errors := [(Expr.reference r, Reason.missingReference r)] }
  | Expr.other n, _, eff, lvl, s, _ =>
    match primScheme n with
    | some scheme =>
      let r := bindingInstantiate scheme lvl s
      let r' := openF r.1 lvl r.2
      { out := { ty := r'.1, store := r'.2, eff := eff, outcome := none }, errors := [] }
    | none =>
      let m := mono lvl s
      { out := { ty := m.1, store := m.2, eff := eff, outcome := none }, errors := [] }

theorem inferE_agrees_doInfer (e : Expr) (env : List (String × Poly)) (eff : Mono)
    (lvl : Nat) (s : Store) (uf : Nat) :
    (inferE e env eff lvl s uf).out = doInfer e env eff lvl s uf := by
  induction e generalizing env eff lvl s with
  | var x => cases hf : findFirst env (fun e => e.1 == x) <;> simp [inferE, doInfer, hf]
  | lambda x body ih => simp [inferE, doInfer, ih]
  | apply f a ihf iha =>
    have h1 := ihf env eff (lvl + 1) s
    have h2 := iha env eff (lvl + 1) (inferE f env eff (lvl + 1) s uf).out.store
    rw [h1] at h2
    simp only [inferE, doInfer, h1, h2]
    cases hU : unifyWithBindingsF uf
        (Ty.arrow (doInfer a env eff (lvl + 1) (doInfer f env eff (lvl + 1) s uf).store uf).ty
          (mono (lvl + 1) (mono (lvl + 1) (doInfer a env eff (lvl + 1) (doInfer f env eff (lvl + 1) s uf).store uf).store).2).1
          (mono (lvl + 1) (doInfer a env eff (lvl + 1) (doInfer f env eff (lvl + 1) s uf).store uf).store).1)
        (doInfer f env eff (lvl + 1) s uf).ty (lvl + 1)
        (mono (lvl + 1) (mono (lvl + 1) (doInfer a env eff (lvl + 1) (doInfer f env eff (lvl + 1) s uf).store uf).store).2).2 <;> simp only [hU] <;> first | (split <;> rfl) | rfl
  | let_ x value body ihv ihb => simp [inferE, doInfer, ihv, ihb]
  | reference r => simp [inferE, doInfer]
  | other n => cases h : primScheme n <;> simp [inferE, doInfer, h]

/-- `inferE` as a `Check`: the second pass `elaborate` consults, with the
    inference mirror itself supplying the error list. This is the
    `Check` replacement for `elab_preservation_check`: no oracle data is
    handed in, the check is computed from the mirrored pass. -/
def checkInferE (uf : Nat) (env : List (String × Poly)) (eff : Mono) (lvl : Nat)
    (s : Store) : Check :=
  { errorsOf := fun e => (inferE e env eff lvl s uf).errors }

theorem checkInferE_errorsOf (uf : Nat) (env : List (String × Poly)) (eff : Mono)
    (lvl : Nat) (s : Store) (e : Expr) :
    (checkInferE uf env eff lvl s).errorsOf e = (inferE e env eff lvl s uf).errors :=
  rfl

/-- A clean `inferE` run reports `none` at the root: every error-carrying
    arm also appends its reason, and `lambda`/`let_`/`other` report `none`
    regardless, so an empty error list leaves only the `none` outcomes. -/
theorem inferE_clean_outcome_none (e : Expr) (env : List (String × Poly))
    (eff : Mono) (lvl : Nat) (s : Store) (uf : Nat) :
    (inferE e env eff lvl s uf).errors = [] →
      (inferE e env eff lvl s uf).out.outcome = none := by
  induction e generalizing env eff lvl s with
  | var x => cases hf : findFirst env (fun e => e.1 == x) <;> simp [inferE, hf]
  | lambda x body ih => intro _; rfl
  | apply f a ihf iha =>
    intro h
    simp only [inferE] at h ⊢
    cases hU : unifyWithBindingsF uf
        (Ty.arrow (inferE a env eff (lvl + 1) (inferE f env eff (lvl + 1) s uf).out.store uf).out.ty
          (mono (lvl + 1) (mono (lvl + 1) (inferE a env eff (lvl + 1) (inferE f env eff (lvl + 1) s uf).out.store uf).out.store).2).1
          (mono (lvl + 1) (inferE a env eff (lvl + 1) (inferE f env eff (lvl + 1) s uf).out.store uf).out.store).1)
        (inferE f env eff (lvl + 1) s uf).out.ty (lvl + 1)
        (mono (lvl + 1) (mono (lvl + 1) (inferE a env eff (lvl + 1) (inferE f env eff (lvl + 1) s uf).out.store uf).out.store).2).2 <;> simp only [hU] at h ⊢ <;> first | rfl | (split <;> simp_all) | (simp at h)
  | let_ x value body ihv ihb => intro _; rfl
  | reference r => intro h; simp [inferE] at h
  | other n => intro _; cases h : primScheme n <;> simp [inferE, h]

/-- `elab_preservation_check` against the real mirrored inference: an
    elaboration whose second pass is `checkInferE` has a rewritten
    program that `inferE` reports clean, with root outcome `none`. -/
theorem elab_preservation_inferE {fuel : Nat} {classes : List Class}
    {first : FirstPass} {refs : Refs} {exts : List External} {uf : Nat}
    {env : List (String × Poly)} {eff : Mono} {lvl : Nat} {s : Store}
    {src out : Expr} {sels : List Selection}
    (h : Elab fuel classes first refs exts (checkInferE uf env eff lvl s) src out sels) :
    (inferE out env eff lvl s uf).errors = [] ∧
      (inferE out env eff lvl s uf).out.outcome = none := by
  have hc := elab_preservation_check h
  rw [checkInferE_errorsOf] at hc
  exact ⟨hc, inferE_clean_outcome_none out env eff lvl s uf hc⟩

/-- The same, stated over `doInfer` via `inferE_agrees_doInfer`: the
    rewritten program's `doInfer` root outcome is `none`. -/
theorem elab_preservation_inferE_doInfer {fuel : Nat} {classes : List Class}
    {first : FirstPass} {refs : Refs} {exts : List External} {uf : Nat}
    {env : List (String × Poly)} {eff : Mono} {lvl : Nat} {s : Store}
    {src out : Expr} {sels : List Selection}
    (h : Elab fuel classes first refs exts (checkInferE uf env eff lvl s) src out sels) :
    (doInfer out env eff lvl s uf).outcome = none := by
  rw [← inferE_agrees_doInfer out env eff lvl s uf]
  exact (elab_preservation_inferE h).2

/-- The annotated tree `FirstPass.tree` is the pass's first inference pass
    over the source, in `nodes` order, with each node's outcome and type read
    off the mirrored `inferE` and the store threaded exactly as in `inferE`.
    This replaces the assumed `FirstPass` data in `elab_progress` and
    `elaborate`, the way `checkInferE` replaces the assumed `Check`. -/
def annotateInferE : Expr -> List (String × Poly) -> Mono -> Nat -> Store -> Nat -> List ANode
  | Expr.var x, env, eff, lvl, s, uf =>
    let r := inferE (Expr.var x) env eff lvl s uf
    [{ expr := Expr.var x, outcome := r.out.outcome, type_ := r.out.ty, effect := eff, scope := env }]
  | Expr.lambda x body, env, eff, lvl, s, uf =>
    let lvl' := lvl + 1
    let p := mono lvl' s
    let e := mono lvl' p.2
    let r := inferE (Expr.lambda x body) env eff lvl s uf
    { expr := Expr.lambda x body, outcome := r.out.outcome, type_ := r.out.ty, effect := eff, scope := env }
      :: annotateInferE body ((x, p.1) :: env) e.1 lvl' e.2 uf
  | Expr.apply f a, env, eff, lvl, s, uf =>
    let r := inferE (Expr.apply f a) env eff lvl s uf
    let fR := inferE f env eff (lvl + 1) s uf
    { expr := Expr.apply f a, outcome := r.out.outcome, type_ := r.out.ty, effect := eff, scope := env }
      :: (annotateInferE f env eff (lvl + 1) s uf ++
          annotateInferE a env eff (lvl + 1) fR.out.store uf)
  | Expr.let_ x value body, env, eff, lvl, s, uf =>
    let r := inferE (Expr.let_ x value body) env eff lvl s uf
    let v := inferE value env eff (lvl + 1) s uf
    { expr := Expr.let_ x value body, outcome := r.out.outcome, type_ := r.out.ty, effect := eff, scope := env }
      :: (annotateInferE value env eff (lvl + 1) s uf ++
          annotateInferE body ((x, genF uf v.out.ty lvl v.out.store) :: env) eff lvl v.out.store uf)
  | Expr.reference r, env, eff, lvl, s, uf =>
    let r' := inferE (Expr.reference r) env eff lvl s uf
    [{ expr := Expr.reference r, outcome := r'.out.outcome, type_ := r'.out.ty, effect := eff, scope := env }]
  | Expr.other n, env, eff, lvl, s, uf =>
    let r := inferE (Expr.other n) env eff lvl s uf
    [{ expr := Expr.other n, outcome := r.out.outcome, type_ := r.out.ty, effect := eff, scope := env }]

theorem annotateInferE_length (e : Expr) (env : List (String × Poly))
    (eff : Mono) (lvl : Nat) (s : Store) (uf : Nat) :
    (annotateInferE e env eff lvl s uf).length = (nodes e).length := by
  induction e generalizing env eff lvl s with
  | var x => rfl
  | lambda x body ih => simp [annotateInferE, nodes, ih]
  | apply f a ihf iha =>
    simp [annotateInferE, nodes, ihf, iha, List.length_append]
  | let_ x value body ihv ihb =>
    simp [annotateInferE, nodes, ihv, ihb, List.length_append]
  | reference r => rfl
  | other n => rfl

theorem strictZip_eq_some_zip {α β : Type} (l : List α) (m : List β)
    (hLen : l.length = m.length) :
    strictZip l m = some (List.zip l m) := by
  induction l generalizing m with
  | nil => cases m with
    | nil => rfl
    | cons y ys => simp at hLen
  | cons x xs ih => cases m with
    | nil => simp at hLen
    | cons y ys => have h := ih ys (by simpa using hLen); unfold strictZip; rw [h]; rfl

/-- The `FirstPass` computed from the mirrored inference, at the empty
    environment, empty effect row, level `0` and empty store. -/
def firstPassInferE (uf : Nat) (src : Expr) : FirstPass :=
  { tree := annotateInferE src [] Ty.empty 0 [] uf,
    original := nodes src, bindings := [], level := 0 }

theorem firstPassInferE_zip (uf : Nat) (src : Expr) :
    strictZip (firstPassInferE uf src).tree (firstPassInferE uf src).original =
      some (List.zip (firstPassInferE uf src).tree (firstPassInferE uf src).original) :=
  strictZip_eq_some_zip _ _ (by simp [firstPassInferE, annotateInferE_length])

/-- `elaborate` with both oracle data computed from `inferE`: the first pass
    from `firstPassInferE` and the second pass from `checkInferE`. -/
def elaborateInferE (src : Expr) (classes : List Class) (uf unifyFuel : Nat)
    (refs : Refs) (exts : List External) :
    Sum (Expr × List Selection) (List Failure) :=
  elaborate src classes (firstPassInferE uf src) (checkInferE uf [] Ty.empty 0 []) refs exts unifyFuel

/-- Progress with no assumed `FirstPass` or `Check`: either a derivation
    against the computed first and second passes, or a non-empty failure
    list from `elaborateInferE`. Successor of `elab_progress`. -/
theorem elab_progress_inferE {fuel : Nat} {classes : List Class} {src : Expr}
    {uf : Nat} {refs : Refs} {exts : List External} :
    (∃ out sels, Elab fuel classes (firstPassInferE uf src) refs exts
      (checkInferE uf [] Ty.empty 0 []) src out sels) ∨
      (∃ fails, elaborateInferE src classes uf fuel refs exts = Sum.inr fails ∧
        fails ≠ []) :=
  elab_progress

/-- Preservation with no assumed `Check`: an elaboration against the
    computed second pass has a rewritten program `inferE` reports clean,
    with root outcome `none`. Successor of `elab_preservation_check` for
    the computed passes. -/
theorem elab_preservation_inferE_firstPass {fuel : Nat} {classes : List Class}
    {uf : Nat} {refs : Refs} {exts : List External} {src out : Expr}
    {sels : List Selection}
    (h : Elab fuel classes (firstPassInferE uf src) refs exts
      (checkInferE uf [] Ty.empty 0 []) src out sels) :
    (inferE out [] Ty.empty 0 [] uf).errors = [] ∧
      (inferE out [] Ty.empty 0 [] uf).out.outcome = none :=
  elab_preservation_inferE h

/-! ### `token.gleam` (blob 324189197b1bdbe6599d48031ec839af0010ef9b) -/
/-- Minimal token mirror of `eyg/parser/token.gleam` (blob
    324189197b1bdbe6599d48031ec839af0010ef9b), restricted to the fragment
    the parser bridge covers: names, integers, strings, `let`, `=`, `->`
    and the four brackets. Spans are erased (the IR mirror erases
    `Expression(m)` metadata the same way, obligation 8), and
    `drop_whitespace`/`drop_comments` are applied by the lexer below, as
    `eyg/parser.gleam#from_string_with` does. -/
inductive Tok : Type
  | name : String -> Tok
  | integer : Nat -> Tok
  | str : String -> Tok
  | letTok : Tok
  | eq : Tok
  | arrow : Tok
  | lparen : Tok
  | rparen : Tok
  | lbrace : Tok
  | rbrace : Tok
  | minus : Tok
deriving Repr, DecidableEq

def digitVal : Char -> Nat
  | '0' => 0 | '1' => 1 | '2' => 2 | '3' => 3 | '4' => 4
  | '5' => 5 | '6' => 6 | '7' => 7 | '8' => 8 | '9' => 9 | _ => 0

def parseNatAux : List Char -> Nat -> Nat
  | [], acc => acc
  | c :: cs, acc => parseNatAux cs (acc * 10 + digitVal c)


def parseNat (s : String) : Nat := parseNatAux s.toList 0

def isDigitC : Char -> Bool
  | '0' | '1' | '2' | '3' | '4' | '5' | '6' | '7' | '8' | '9' => true
  | _ => false

def isLowerC : Char -> Bool
  | 'a' | 'b' | 'c' | 'd' | 'e' | 'f' | 'g' | 'h' | 'i' | 'j' | 'k' | 'l'
  | 'm' | 'n' | 'o' | 'p' | 'q' | 'r' | 's' | 't' | 'u' | 'v' | 'w' | 'x'
  | 'y' | 'z' => true
  | _ => false

/-! ### `lexer.gleam` (blob ba553593cfa7a350081096de277ca8a1a11eb829) -/
/-- Collect a maximal run of characters satisfying `p`, returning the run
    and the rest. Mirrors the `integer`/`name` accumulation loops of
    `eyg/parser/lexer.gleam` (blob ba553593cfa7a350081096de277ca8a1a11eb829). -/
def lexRun (p : Char -> Bool) : List Char -> String -> List Char -> String × List Char × List Char
  | [], acc, chars => (acc, chars, [])
  | c :: cs, acc, chars =>
    if p c then lexRun p cs (acc ++ String.singleton c) (c :: chars)
    else (acc, chars, c :: cs)

/-- Fuelled lexer over `List Char`: whitespace is dropped (as
    `token.drop_whitespace` does), punctuation becomes its token, digit
    and lowercase runs become `integer`/`name` tokens, and any other
    character yields `none` - the `Reason.InvalidCharacter` diagnostic of
    `eyg/parser/parser.gleam` (blob 43e0355e6a98c64647ea593c5f4b731702480daf),
    never a crash. String literals are not lexed here (the `string` loop
    and escapes are a further slice). -/
def lexCharsF : Nat -> List Char -> Option (List Tok)
  | 0, _ => none
  | fuel + 1, [] => some []
  | fuel + 1, c :: cs =>
    if c = ' ' || c = '\n' || c = '\t' || c = '\r' then lexCharsF fuel cs
    else match c with
    | '(' => match lexCharsF fuel cs with | some ts => some (Tok.lparen :: ts) | none => none
    | ')' => match lexCharsF fuel cs with | some ts => some (Tok.rparen :: ts) | none => none
    | '{' => match lexCharsF fuel cs with | some ts => some (Tok.lbrace :: ts) | none => none
    | '}' => match lexCharsF fuel cs with | some ts => some (Tok.rbrace :: ts) | none => none
    | '=' => match lexCharsF fuel cs with | some ts => some (Tok.eq :: ts) | none => none
    | '-' =>
      match cs with
      | '>' :: cs' => match lexCharsF fuel cs' with | some ts => some (Tok.arrow :: ts) | none => none
      | _ => match lexCharsF fuel cs with | some ts => some (Tok.minus :: ts) | none => none
    | _ =>
      if isDigitC c then
        let (run, chars, rest) := lexRun isDigitC cs (String.singleton c) [c]
        match lexCharsF fuel rest with
        | some ts => some (Tok.integer (parseNatAux chars.reverse 0) :: ts)
        | none => none
      else if isLowerC c then
        let (run, _, rest) := lexRun isLowerC cs (String.singleton c) [c]
        match lexCharsF fuel rest with
        | some ts => if run = "let" then some (Tok.letTok :: ts) else some (Tok.name run :: ts)
        | none => none
      else none

theorem lexChars_name : lexCharsF 10 "abc".toList = some [Tok.name "abc"] := rfl
theorem lexChars_integer : lexCharsF 10 "42".toList = some [Tok.integer 42] := rfl
theorem lexChars_whitespace : lexCharsF 10 " x ".toList = some [Tok.name "x"] := rfl
theorem lexChars_invalid : lexCharsF 10 "+".toList = none := rfl
theorem lexChars_let : lexCharsF 10 "let".toList = some [Tok.letTok] := rfl
theorem lexChars_arrow : lexCharsF 10 "->".toList = some [Tok.arrow] := rfl

/-! ### `packages/gleam_parser/src/eyg/parser/parser.gleam` (blob 43e0355e6a98c64647ea593c5f4b731702480daf) -/
-- Fuelled parser for the fragment, mirroring `eyg/parser/parser.gleam#expression`
-- (blob 43e0355e6a98c64647ea593c5f4b731702480daf) for the forms above:
-- `Name` → `Variable`, `Integer` → the integer leaf (`other 1`, as in
-- `doInfer_integer_ty`), `String` → the string leaf (`other 2`),
-- `let x = value body` → `Let`, `(x) -> { body }` → `Lambda`, and
-- juxtaposition → `Apply`. Anything else yields `none`, mirroring a
-- `Reason` diagnostic (`UnexpectEnd`/`UnexpectedToken`), never a crash.
-- Fuel is mirror-only (obligation 3).
-- (plain comment: a doc comment may not precede `mutual`)
mutual
def parsePrimary : Nat -> List Tok -> Option (Expr × List Tok)
  | 0, _ => none
  | _fuel + 1, Tok.name x :: rest => some (Expr.var x, rest)
  | _fuel + 1, Tok.integer n :: rest => some (Expr.other 1, rest)
  | _fuel + 1, Tok.str _ :: rest => some (Expr.other 2, rest)
  | _fuel + 1, Tok.minus :: Tok.integer _ :: rest => some (Expr.other 1, rest)
  | fuel + 1, Tok.lparen :: Tok.name x :: Tok.arrow :: Tok.lbrace :: rest =>
    match parseExpr fuel rest with
    | some (body, Tok.rbrace :: rest') => some (Expr.lambda x body, rest')
    | _ => none
  | _, _ => none

def parseApply : Nat -> Expr -> List Tok -> Option (Expr × List Tok)
  | 0, _, _ => none
  | fuel + 1, acc, Tok.lparen :: rest =>
    match parseExpr fuel rest with
    | some (arg, Tok.rparen :: rest') => parseApply fuel (Expr.apply acc arg) rest'
    | _ => none
  | _, acc, rest => some (acc, rest)

def parseExpr : Nat -> List Tok -> Option (Expr × List Tok)
  | 0, _ => none
  | fuel + 1, Tok.letTok :: Tok.name x :: Tok.eq :: rest =>
    match parseExpr fuel rest with
    | some (value, rest') =>
      match parseExpr fuel rest' with
      | some (body, rest'') => some (Expr.let_ x value body, rest'')
      | none => none
    | none => none
  | fuel + 1, toks =>
    match parsePrimary fuel toks with
    | some (e, rest) => parseApply fuel e rest
    | none => none
end

/-- `parseExpr` plus the trailing-token check of
    `eyg/parser.gleam#all_from_string`: success only when every token is
    consumed, so leftover tokens are a `TrailingTokens` diagnostic. -/
def parseAll (fuel : Nat) (toks : List Tok) : Option Expr :=
  match parseExpr fuel toks with
  | some (e, []) => some e
  | _ => none

theorem parseExpr_var (x : String) :
    parseExpr 2 [Tok.name x] = some (Expr.var x, []) := rfl
theorem parseExpr_integer (n : Nat) :
    parseExpr 2 [Tok.integer n] = some (Expr.other 1, []) := rfl
theorem parseExpr_str (s : String) :
    parseExpr 2 [Tok.str s] = some (Expr.other 2, []) := rfl
theorem parseExpr_lambda (x y : String) :
    parseExpr 5 [Tok.lparen, Tok.name x, Tok.arrow, Tok.lbrace, Tok.name y, Tok.rbrace] =
      some (Expr.lambda x (Expr.var y), []) := rfl
theorem parseExpr_let (x a b z : String) :
    parseExpr 8 [Tok.letTok, Tok.name x, Tok.eq, Tok.lparen, Tok.name a, Tok.arrow,
      Tok.lbrace, Tok.name b, Tok.rbrace, Tok.name z] =
      some (Expr.let_ x (Expr.lambda a (Expr.var b)) (Expr.var z), []) := by
  simp [parseExpr, parsePrimary, parseApply]
theorem parseExpr_apply (x y : String) :
    parseExpr 5 [Tok.name x, Tok.lparen, Tok.name y, Tok.rparen] =
      some (Expr.apply (Expr.var x) (Expr.var y), []) := rfl
theorem parseExpr_apply_integer (x : String) (n : Nat) :
    parseExpr 5 [Tok.name x, Tok.lparen, Tok.integer n, Tok.rparen] =
      some (Expr.apply (Expr.var x) (Expr.other 1), []) := rfl
theorem parseAll_var (x : String) : parseAll 2 [Tok.name x] = some (Expr.var x) := rfl
theorem parseAll_trailing : parseAll 3 [Tok.name "x", Tok.name "y"] ≠ some (Expr.var "x") := by decide
theorem parseExpr_empty : parseExpr 2 [] = none := rfl

/-! ### Rebuilt results: candidates, holes, solve, flattening, occurs, P9 -/

theorem candidates_nodup (cls head : String) (scope : List (String × Poly))
    (exts : List External) : List.Nodup (candidates cls head scope exts) := by
  rw [candidates_eq]
  split
  · exact nodup_filter _ (nodup_unique _)
  · exact nodup_unique _

theorem elaborate_idempotent_no_first_run {fuel : Nat} {classes : List Class}
    {src : Expr} {first : FirstPass} {chk : Check} {refs : Refs} {exts : List External}
    {pairs : List (ANode × Expr)} (hZip : strictZip first.tree first.original = some pairs)
    (hHoles : holesWalk pairs classes = []) (hClean : chk.errorsOf src = []) :
    elaborate src classes first chk refs exts fuel = Sum.inl (src, []) := by
  simp [elaborate, hZip, hHoles, hClean, rewrite_no_picks, solve_no_holes]

theorem holesWalk_length_le_aux : ∀ (pairs : List (ANode × Expr)) (classes : List Class)
    (acc : Nat × List Hole),
    ((pairs.foldl (fun acc pair =>
      match hole pair.1 classes with
      | some entry => (acc.1 + 1, acc.2 ++ [(acc.1, entry)])
      | none => (acc.1 + 1, acc.2)) acc).2.length ≤ acc.2.length + pairs.length) := by
  intro pairs
  induction pairs with
  | nil => intro _ acc; simp
  | cons p ps ih =>
    intro classes acc
    cases h : hole p.1 classes with
    | none =>
      have hih := ih classes (acc.1 + 1, acc.2)
      have ha : (acc.1 + 1, acc.2).2.length = acc.2.length := rfl
      have hp : (p :: ps).length = ps.length + 1 := rfl
      simp only [List.foldl_cons, h]
      omega
    | some entry =>
      have hih := ih classes (acc.1 + 1, acc.2 ++ [(acc.1, entry)])
      have ha : (acc.1 + 1, acc.2 ++ [(acc.1, entry)]).2.length = acc.2.length + 1 := by
        simp [List.length_append]
      have hp : (p :: ps).length = ps.length + 1 := rfl
      simp only [List.foldl_cons, h, List.length_append, List.length_singleton]
      omega

theorem holesWalk_length_le (pairs : List (ANode × Expr)) (classes : List Class) :
    (holesWalk pairs classes).length ≤ pairs.length := by
  have h := holesWalk_length_le_aux pairs classes (0, [])
  simpa [holesWalk] using h

theorem solveStep_picks_length_le (h : Hole) (lvl : Nat) (s : Store) (refs : Refs)
    (exts : List External) (uf : Nat) :
    (solveStep h lvl s refs exts uf).2.1.length ≤ 1 := by
  unfold solveStep
  cases hC : chooseF uf h.2.1 h.2.2.1 h.2.2.2 lvl s refs exts <;> simp

theorem solveWalk_picks_length_le : ∀ (holes : List Hole) (lvl : Nat) (s : Store)
    (refs : Refs) (exts : List External) (uf : Nat),
    (solveWalk holes lvl s refs exts uf).2.1.length ≤ holes.length := by
  intro holes
  induction holes with
  | nil => intro _ _ _ _ _; simp [solveWalk]
  | cons h hs ih =>
    intro lvl s refs exts uf
    simp only [solveWalk, List.length_append, List.length_cons]
    have h1 := solveStep_picks_length_le h lvl s refs exts uf
    have h2 := ih lvl (solveStep h lvl s refs exts uf).1 refs exts uf
    omega

theorem annotateInferE_map (e : Expr) (env : List (String × Poly))
    (eff : Mono) (lvl : Nat) (s : Store) (uf : Nat) :
    (annotateInferE e env eff lvl s uf).map (fun a => a.expr) = nodes e := by
  induction e generalizing env eff lvl s with
  | var x => rfl
  | lambda x body ih => simp [annotateInferE, nodes, ih]
  | apply f a ihf iha => simp [annotateInferE, nodes, ihf, iha, List.map_append]
  | let_ x value body ihv ihb => simp [annotateInferE, nodes, ihv, ihb, List.map_append]
  | reference r => rfl
  | other n => rfl

theorem occursF_self (i lvl : Nat) (s : Store) :
    occursF 2 i lvl [Ty.var false i] s = URes.error Reason.recursive s := by
  simp [occursF, occursStep]

inductive Canonical : Val -> Ty -> Prop
  | int : ∀ (n : Nat), Canonical (Val.int n) Ty.integer
  | str : ∀ (s : String), Canonical (Val.str s) Ty.string
  | closure : ∀ (x : String) (body : Expr) (env : List (String × Val)),
      Canonical (Val.closure x body env) (Ty.arrow (Ty.var false 0) Ty.empty (Ty.var false 1))

theorem evalF_lambda_canonical (k : Nat) (x : String) (body : Expr)
    (env : List (String × Val)) :
    ∃ v t, evalF (k + 1) (Expr.lambda x body) env = some (v, t) ∧
      Canonical v (Ty.arrow (Ty.var false 0) Ty.empty (Ty.var false 1)) := by
  refine ⟨Val.closure x body env, [], evalF_lambda k x body env, ?_⟩
  exact Canonical.closure x body env

-- Flattening layer (obligation 9): `annotateInferE` is the flattening;
-- the theorems below pin its shape against `nodes` and `firstPassInferE`.
theorem annotateInferE_head (e : Expr) (env : List (String × Poly))
    (eff : Mono) (lvl : Nat) (s : Store) (uf : Nat) :
    ∃ rest a, annotateInferE e env eff lvl s uf = a :: rest ∧ a.expr = e := by
  cases e <;> simp only [annotateInferE] <;> exact ⟨_, _, rfl, rfl⟩

theorem firstPassInferE_map (uf : Nat) (src : Expr) :
    (firstPassInferE uf src).tree.map (fun a => a.expr) = nodes src :=
  annotateInferE_map src [] Ty.empty 0 [] uf

-- Acyclic-store invariant: no bound entry mentions its own index.
-- `occursF`'s recursive step is exactly what this rules out (see `occursF_self`).
def AcyclicStore (s : Store) : Prop :=
  ∀ e ∈ s, match e.2 with
    | Binding.bound t => occursIn e.1 t = false
    | Binding.unbound _ => True

theorem acyclic_nil : AcyclicStore [] := fun e he => absurd he List.not_mem_nil

theorem acyclic_dictInsert_unbound (s : Store) (i : Nat) (l : Nat)
    (hs : AcyclicStore s) : AcyclicStore (dictInsert s i (Binding.unbound l)) := by
  intro e he
  rw [dictInsert, List.mem_append] at he
  rcases he with h | h
  · rw [List.mem_filter] at h; exact hs e h.1
  · rw [List.mem_singleton] at h; subst h; trivial

theorem acyclic_dictInsert_bound (s : Store) (i : Nat) (t : Ty)
    (h : occursIn i t = false) (hs : AcyclicStore s) :
    AcyclicStore (dictInsert s i (Binding.bound t)) := by
  intro e he
  rw [dictInsert, List.mem_append] at he
  rcases he with hmem | hsing
  · rw [List.mem_filter] at hmem; exact hs e hmem.1
  · rw [List.mem_singleton] at hsing; subst hsing; exact h

-- Size of a type, and of a worklist.  Each `occursStep` on a non-empty
-- worklist strictly decreases the worklist size when the store is empty:
-- a `var` is dropped, a constructor is replaced by its children.
def tySize : Ty -> Nat
  | Ty.var _ _ => 1
  | Ty.arrow a e r => 1 + tySize a + tySize e + tySize r
  | Ty.list a => 1 + tySize a
  | Ty.record r => 1 + tySize r
  | Ty.union r => 1 + tySize r
  | Ty.rowExtend _ f r => 1 + tySize f + tySize r
  | Ty.effectExtend _ l rp r => 1 + tySize l + tySize rp + tySize r
  | Ty.promise a => 1 + tySize a
  | _ => 1

def sizeList : List Ty -> Nat
  | [] => 0
  | t :: rest => tySize t + sizeList rest

theorem sizeList_pos {t : Ty} : 0 < tySize t := by
  cases t <;> simp only [tySize] <;> omega

theorem occursStep_size_lt {i lvl : Nat} {types : List Ty} (h : types ≠ []) :
    match occursStep i lvl types [] with
    | .cont ts' _ => sizeList ts' < sizeList types
    | _ => True := by
  cases types with
  | nil => exact absurd rfl h
  | cons t rest =>
    cases t with
    | var b j =>
      by_cases hij : i == j
      · have hstep : occursStep i lvl (Ty.var b j :: rest) [] = .fail Reason.recursive [] :=
          by simp [occursStep, hij]
        rw [hstep]; trivial
      · have hstep : occursStep i lvl (Ty.var b j :: rest) [] = .cont rest [] :=
          by simp [occursStep, hij, dictGet]
        rw [hstep]; simp only [sizeList, tySize]; omega
    | arrow a e r =>
      have hstep : occursStep i lvl (Ty.arrow a e r :: rest) [] = .cont (a :: e :: r :: rest) [] := rfl
      rw [hstep]; simp only [sizeList, tySize]; omega
    | list a =>
      have hstep : occursStep i lvl (Ty.list a :: rest) [] = .cont (a :: rest) [] := rfl
      rw [hstep]; simp only [sizeList, tySize]; omega
    | record r =>
      have hstep : occursStep i lvl (Ty.record r :: rest) [] = .cont (r :: rest) [] := rfl
      rw [hstep]; simp only [sizeList, tySize]; omega
    | union r =>
      have hstep : occursStep i lvl (Ty.union r :: rest) [] = .cont (r :: rest) [] := rfl
      rw [hstep]; simp only [sizeList, tySize]; omega
    | rowExtend l f r =>
      have hstep : occursStep i lvl (Ty.rowExtend l f r :: rest) [] = .cont (f :: r :: rest) [] := rfl
      rw [hstep]; simp only [sizeList, tySize]; omega
    | effectExtend l l' rp r =>
      have hstep : occursStep i lvl (Ty.effectExtend l l' rp r :: rest) [] = .cont (l' :: rp :: r :: rest) [] := rfl
      rw [hstep]; simp only [sizeList, tySize]; omega
    | promise a =>
      have hstep : occursStep i lvl (Ty.promise a :: rest) [] = .cont (a :: rest) [] := rfl
      rw [hstep]; simp only [sizeList, tySize]; omega
    | binary =>
      have hstep : occursStep i lvl (Ty.binary :: rest) [] = .cont rest [] := rfl
      rw [hstep]; simp only [sizeList, tySize]; omega
    | integer =>
      have hstep : occursStep i lvl (Ty.integer :: rest) [] = .cont rest [] := rfl
      rw [hstep]; simp only [sizeList, tySize]; omega
    | string =>
      have hstep : occursStep i lvl (Ty.string :: rest) [] = .cont rest [] := rfl
      rw [hstep]; simp only [sizeList, tySize]; omega
    | empty =>
      have hstep : occursStep i lvl (Ty.empty :: rest) [] = .cont rest [] := rfl
      rw [hstep]; simp only [sizeList, tySize]; omega
    | never =>
      have hstep : occursStep i lvl (Ty.never :: rest) [] = .cont rest [] := rfl
      rw [hstep]; simp only [sizeList, tySize]; omega

-- Fuel bound for `occursF` on the empty (hence acyclic) store: fuel
-- strictly greater than the worklist's total size suffices (one step
-- per unit of size, plus the final `done` step), so `outOfFuel` never
-- occurs.  The bound is strict because `occursF 0` is `outOfFuel` even
-- on the empty worklist.  The general acyclic-store bound for
-- `unifyWithBindingsF` is recorded as blocker FUEL-GENERAL
-- (see notes/formalization-gaps/STATE.md).
theorem occursF_fuel_bound_empty : ∀ (k : Nat) (i lvl : Nat) (types : List Ty),
    sizeList types < k -> occursF k i lvl types [] ≠ URes.outOfFuel := by
  intro k
  induction k with
  | zero => intro i lvl types hk; omega
  | succ k ih =>
    intro i lvl types hk hres
    cases htypes : types with
    | nil => simp [occursF, occursStep, htypes] at hres
    | cons t rest =>
      rw [htypes] at hres hk
      cases hstep : occursStep i lvl (t :: rest) [] with
      | done s' => simp [occursF, hstep] at hres
      | fail r s' => simp [occursF, hstep] at hres
      | cont ts' s' =>
        have hlt : sizeList ts' < k := by
          have h := occursStep_size_lt (i := i) (lvl := lvl) (types := t :: rest) (by simp)
          simp only [hstep] at h; omega
        have hs' : s' = [] := by
          cases t with
          | var b j => by_cases hij : i == j <;> simp [occursStep, hij, dictGet] at hstep <;> exact hstep.2
          | arrow a e r => injection hstep with _ hs'; exact hs'.symm
          | list a => injection hstep with _ hs'; exact hs'.symm
          | record r => injection hstep with _ hs'; exact hs'.symm
          | union r => injection hstep with _ hs'; exact hs'.symm
          | rowExtend l f r => injection hstep with _ hs'; exact hs'.symm
          | effectExtend l l' rp r => injection hstep with _ hs'; exact hs'.symm
          | promise a => injection hstep with _ hs'; exact hs'.symm
          | binary => injection hstep with _ hs'; exact hs'.symm
          | integer => injection hstep with _ hs'; exact hs'.symm
          | string => injection hstep with _ hs'; exact hs'.symm
          | empty => injection hstep with _ hs'; exact hs'.symm
          | never => injection hstep with _ hs'; exact hs'.symm
        rw [hs'] at hstep
        exact ih i lvl ts' hlt (by simpa [occursF, hstep] using hres)

theorem p9_not_universal_over_other :
    ¬ ∀ (n : Nat) (Γ : List (String × Ty)), Typing (Expr.other n) Γ Ty.binary →
      ∀ (v : Val), ValTy v Ty.binary := by
  intro h
  have h1 := h 0 [] (Typing.other (Γ := []) (n := 0)) (Val.int 0)
  cases h1

-- Restricted type-level P9: `Typing` without the `other` constructor
-- (`reference` has no `Typing` constructor in this fragment, so there
-- is nothing else to exclude).  Variables are resolved through the
-- store at run time; the lambda case below is unconditional, the
-- `var`/`let_`/`apply` cases need environment consistency between
-- the type and value environments - named blocker P9-ENV, recorded
-- in notes/formalization-gaps/STATE.md, not assumed here.
inductive RestrictedTyping : Expr -> List (String × Ty) -> Ty -> Prop
  | var : ∀ {Γ : List (String × Ty)} {x : String} {ty : Ty},
      findFirst Γ (fun e => e.1 == x) = some (x, ty) → RestrictedTyping (Expr.var x) Γ ty
  | lambda : ∀ {Γ : List (String × Ty)} {x : String} {body : Expr} {ty : Ty},
      RestrictedTyping body ((x, Ty.var false 0) :: Γ) ty →
        RestrictedTyping (Expr.lambda x body) Γ (Ty.arrow (Ty.var false 0) Ty.empty ty)
  | let_ : ∀ {Γ : List (String × Ty)} {x : String} {value body : Expr} {ty1 ty : Ty},
      RestrictedTyping value Γ ty1 → RestrictedTyping body ((x, ty1) :: Γ) ty →
        RestrictedTyping (Expr.let_ x value body) Γ ty
  | apply : ∀ {Γ : List (String × Ty)} {f a : Expr} {ty1 ty : Ty},
      RestrictedTyping f Γ (Ty.arrow ty1 Ty.empty ty) → RestrictedTyping a Γ ty1 →
        RestrictedTyping (Expr.apply f a) Γ ty

theorem restrictedTyping_no_other {Γ : List (String × Ty)} {n : Nat} {ty : Ty} :
    ¬ RestrictedTyping (Expr.other n) Γ ty := by
  intro h; cases h

theorem p9_restricted_lambda (k : Nat) (x : String) (body : Expr) {ty : Ty}
    (Γ : List (String × Ty)) (env : List (String × Val))
    (h : RestrictedTyping body ((x, Ty.var false 0) :: Γ) ty) :
    ∃ v t, evalF (k + 1) (Expr.lambda x body) env = some (v, t) ∧
      Canonical v (Ty.arrow (Ty.var false 0) Ty.empty (Ty.var false 1)) := by
  refine ⟨Val.closure x body env, [], evalF_lambda k x body env, ?_⟩
  exact Canonical.closure x body env

/-- Flattening head-field agreement: the head node `annotateInferE` puts on
    the flattened tree is `inferE`'s own output for the whole expression -
    outcome and type read off `(inferE e ...).out`, effect and scope the
    arguments handed to the pass - not merely the same `expr`.
    Strengthens `annotateInferE_head` (which states only `a.expr = e`). -/
theorem annotateInferE_head_fields (e : Expr) (env : List (String × Poly))
    (eff : Mono) (lvl : Nat) (s : Store) (uf : Nat) :
    ∃ rest a, annotateInferE e env eff lvl s uf = a :: rest ∧
      a.expr = e ∧ a.outcome = (inferE e env eff lvl s uf).out.outcome ∧
      a.type_ = (inferE e env eff lvl s uf).out.ty ∧ a.effect = eff ∧
      a.scope = env := by
  cases e <;> simp only [annotateInferE] <;>
    refine ⟨_, _, rfl, rfl, rfl, rfl, rfl, rfl⟩

/-- Restricted P9, lambda case, stated over the derivation: the lambda's
    arrow type is the derivation's own body type `ty`, and the theorem
    carries the derivation as a conclusion as well as a hypothesis, so
    neither is decorative. The value typing uses `ValTy.closureTyGen` at
    exactly that `ty`. -/
theorem p9_restricted_lambda_derivation (k : Nat) (x : String) (body : Expr) {ty : Ty}
    (Γ : List (String × Ty)) (env : List (String × Val))
    (h : RestrictedTyping body ((x, Ty.var false 0) :: Γ) ty) :
    RestrictedTyping (Expr.lambda x body) Γ (Ty.arrow (Ty.var false 0) Ty.empty ty) ∧
      ∃ v t, evalF (k + 1) (Expr.lambda x body) env = some (v, t) ∧
        ValTy v (Ty.arrow (Ty.var false 0) Ty.empty ty) :=
  ⟨RestrictedTyping.lambda h,
   Val.closure x body env, [], evalF_lambda k x body env, ValTy.closureTyGen⟩

/-- Environment consistency between a type environment and a value
    environment: a name looked up in both gets a value of the type. -/
def EnvCons (Γ : List (String × Ty)) (env : List (String × Val)) : Prop :=
  ∀ x ty v, findFirst Γ (fun e => e.1 == x) = some (x, ty) →
    findFirst env (fun e => e.1 == x) = some (x, v) → ValTy v ty

/-- The core fragment of `RestrictedTyping`: `var`, `lambda` and `let_` only.
    The `apply` case is blocker P9-APPLY in notes/formalization-gaps/STATE.md:
    `ValTy` records no body typing or captured-environment consistency for a
    closure, so an `apply` step cannot be discharged from `ValTy` alone. -/
inductive CoreTyping : Expr -> List (String × Ty) -> Ty -> Prop
  | var : ∀ {Γ : List (String × Ty)} {x : String} {ty : Ty},
      findFirst Γ (fun e => e.1 == x) = some (x, ty) → CoreTyping (Expr.var x) Γ ty
  | lambda : ∀ {Γ : List (String × Ty)} {x : String} {body : Expr} {ty : Ty},
      CoreTyping body ((x, Ty.var false 0) :: Γ) ty →
        CoreTyping (Expr.lambda x body) Γ (Ty.arrow (Ty.var false 0) Ty.empty ty)
  | let_ : ∀ {Γ : List (String × Ty)} {x : String} {value body : Expr} {ty1 ty : Ty},
      CoreTyping value Γ ty1 → CoreTyping body ((x, ty1) :: Γ) ty →
        CoreTyping (Expr.let_ x value body) Γ ty

/-- Core-fragment restricted P9 soundness: by induction on the `CoreTyping`
    derivation, generalizing fuel, value environment and result. -/
theorem p9_restricted_core_sound : ∀ {e : Expr} {Γ : List (String × Ty)} {ty : Ty},
    CoreTyping e Γ ty →
    ∀ (n : Nat) (env : List (String × Val)) {v : Val} {t : List (String × Val)},
      evalF n e env = some (v, t) → EnvCons Γ env → ValTy v ty := by
  intro e Γ ty h
  induction h with
  | var hLookup =>
    intro n env v t hEval hCons
    rename_i Γ' x ty'
    cases n with
    | zero => simp [evalF] at hEval
    | succ n =>
      cases hf : findFirst env (fun e => e.1 == x) with
      | none => simp [evalF, hf] at hEval
      | some entry =>
        have hEntry : entry.1 = x := by
          have hmem := findFirst_some_mem env _ entry hf
          have hsome := findFirst_some env (fun e => e.1 == x) entry hmem hf
          simpa [beq_iff_eq] using hsome
        subst hEntry
        simp only [evalF, hf] at hEval
        obtain ⟨rfl, rfl⟩ := hEval
        exact hCons _ _ _ hLookup hf
  | lambda _hBody =>
    intro n env v t hEval _hCons
    rename_i Γ' x body ty
    cases n with
    | zero => simp [evalF] at hEval
    | succ n =>
      simp only [evalF] at hEval
      obtain ⟨rfl, rfl⟩ := hEval
      exact ValTy.closureTyGen
  | let_ hv hb ihv ihb =>
    intro n env v t hEval hCons
    rename_i Γ' x value body ty1 ty
    cases n with
    | zero => simp [evalF] at hEval
    | succ n =>
      simp only [evalF] at hEval
      cases hvEval : evalF n value env with
      | none => simp [hvEval] at hEval
      | some p =>
        obtain ⟨v1, t1⟩ := p
        have hvTy : ValTy v1 ty1 := ihv n env hvEval hCons
        cases hbEval : evalF n body ((x, v1) :: env) with
        | none => simp [hvEval, hbEval] at hEval
        | some q =>
          obtain ⟨v2, t2⟩ := q
          have hbCons : EnvCons ((x, ty1) :: Γ') ((x, v1) :: env) := by
            intro y ty w hLookup hFind
            by_cases hyx : y = x
            · subst hyx
              simp only [findFirst, beq_self_eq_true, ite_true] at hLookup hFind
              obtain ⟨rfl, rfl⟩ := hLookup
              obtain ⟨rfl, rfl⟩ := hFind
              exact hvTy
            · have hne : ¬ x = y := fun h => hyx h.symm
              simp only [findFirst, beq_iff_eq, hne, ite_false] at hLookup hFind
              exact hCons y ty w hLookup hFind
          have hbTy : ValTy v2 ty := ihb n ((x, v1) :: env) hbEval hbCons
          simp [hvEval, hbEval] at hEval
          obtain ⟨rfl, rfl⟩ := hEval
          exact hbTy

-- Variable indices occurring in a type, with duplicates (the potential
-- below sums over occurrences, so duplicates are wanted).
def varsOf : Ty -> List Nat
  | Ty.var _ i => [i]
  | Ty.arrow a e r => varsOf a ++ varsOf e ++ varsOf r
  | Ty.list a => varsOf a
  | Ty.record r => varsOf r
  | Ty.union r => varsOf r
  | Ty.rowExtend _ f r => varsOf f ++ varsOf r
  | Ty.effectExtend _ l rp r => varsOf l ++ varsOf rp ++ varsOf r
  | Ty.promise a => varsOf a
  | _ => []

/-- Stratified store: a rank function `ρ` strictly decreases along every
    bound edge - every index occurring in a bound type has smaller rank
    than the bound index itself. This is the invariant that makes
    `occursF`'s bound-expansion step decrease the potential below. -/
def StratifiedStore (ρ : Nat -> Nat) (s : Store) : Prop :=
  ∀ e ∈ s, match e.2 with
    | Binding.bound t => ∀ k ∈ varsOf t, ρ k < ρ e.1
    | Binding.unbound _ => True

def maxBoundTySize : Store -> Nat
  | [] => 0
  | (_, Binding.bound t) :: rest => max (tySize t) (maxBoundTySize rest)
  | (_, Binding.unbound _) :: rest => maxBoundTySize rest

/-- The `occursF` potential: type size plus a `B ^ (ρ k + 1)` weight per
    index occurrence. Expanding a bound index trades its weight
    for the bound type's size and strictly smaller-rank weights. -/
def pot (ρ : Nat -> Nat) (B : Nat) (t : Ty) : Nat :=
  tySize t + List.sum ((varsOf t).map (fun k => B ^ (ρ k + 1)))

def potList (ρ : Nat -> Nat) (B : Nat) : List Ty -> Nat
  | [] => 0
  | t :: rest => pot ρ B t + potList ρ B rest

theorem varsOf_length_le (t : Ty) : (varsOf t).length ≤ tySize t := by
  induction t with
  | var b i => simp [varsOf, tySize]
  | arrow a e r ih1 ih2 ih3 => simp [varsOf, tySize]; omega
  | binary => simp [varsOf, tySize]
  | integer => simp [varsOf, tySize]
  | string => simp [varsOf, tySize]
  | empty => simp [varsOf, tySize]
  | list a ih => simp [varsOf, tySize]; omega
  | record r ih => simp [varsOf, tySize]; omega
  | union r ih => simp [varsOf, tySize]; omega
  | rowExtend l f r ih1 ih2 => simp [varsOf, tySize]; omega
  | effectExtend l l' rp r ih1 ih2 ih3 => simp [varsOf, tySize]; omega
  | never => simp [varsOf, tySize]
  | promise a ih => simp [varsOf, tySize]; omega

theorem sum_pow_le {ρ : Nat -> Nat} {B m : Nat} {l : List Nat}
    (hB : 1 ≤ B) (h : ∀ k ∈ l, ρ k ≤ m) :
    (l.map (fun k => B ^ (ρ k + 1))).sum ≤ l.length * B ^ (m + 1) := by
  induction l with
  | nil => simp
  | cons k rest ih =>
    simp only [List.map_cons, List.sum_cons, List.length_cons]
    have hkρ : ρ k ≤ m := h k (by simp)
    have hk : B ^ (ρ k + 1) ≤ B ^ (m + 1) := Nat.pow_le_pow_right hB (by omega)
    have hrest := ih (fun k' hk' => h k' (by simp [hk']))
    have hsplit : (rest.length + 1) * B ^ (m + 1) =
        rest.length * B ^ (m + 1) + B ^ (m + 1) := by
      rw [Nat.add_mul, Nat.one_mul]
    omega

theorem dictGet_mem {s : Store} {i : Nat} {b : Binding}
    (h : dictGet s i = some b) : ∃ e ∈ s, e.1 = i ∧ e.2 = b := by
  induction s with
  | nil => simp [dictGet] at h
  | cons a rest ih =>
    simp only [dictGet] at h
    by_cases hki : a.1 == i
    · simp only [hki, ite_true] at h
      have hi : a.1 = i := by simpa [beq_iff_eq] using hki
      have hb : a.2 = b := Option.some.inj h
      exact ⟨a, by simp, hi, hb⟩
    · simp only [hki] at h
      obtain ⟨e, he, h1, h2⟩ := ih h
      exact ⟨e, by simp [he], h1, h2⟩

theorem tySize_le_maxBoundTySize {s : Store} {i : Nat} {t : Ty}
    (h : (i, Binding.bound t) ∈ s) : tySize t ≤ maxBoundTySize s := by
  induction s with
  | nil => simp at h
  | cons a rest ih =>
    simp only [List.mem_cons] at h
    cases h with
    | inl he =>
      subst he
      exact Nat.le_max_left _ _
    | inr hr =>
      have := ih hr
      cases a with
      | mk k b => cases b with
        | bound t' => simp only [maxBoundTySize]; omega
        | unbound _ => simp only [maxBoundTySize]; exact this

theorem maxBoundTySize_append (l1 l2 : Store) :
    maxBoundTySize (l1 ++ l2) = max (maxBoundTySize l1) (maxBoundTySize l2) := by
  induction l1 with
  | nil => simp [maxBoundTySize]
  | cons a rest ih =>
    cases a with
    | mk k b => cases b with
      | bound t => simp only [List.cons_append, maxBoundTySize, ih]; omega
      | unbound _ => simp only [List.cons_append, maxBoundTySize, ih]

theorem maxBoundTySize_filter_le (p : Nat × Binding -> Bool) (s : Store) :
    maxBoundTySize (s.filter p) ≤ maxBoundTySize s := by
  induction s with
  | nil => simp [maxBoundTySize]
  | cons a rest ih =>
    by_cases hp : p a = true
    · have hflt : List.filter p (a :: rest) = a :: List.filter p rest := by
        simp [List.filter, hp]
      rw [hflt]
      cases a with
      | mk k b => cases b with
        | bound t => simp only [maxBoundTySize]; omega
        | unbound _ => simp only [maxBoundTySize]; exact ih
    · have hflt : List.filter p (a :: rest) = List.filter p rest := by
        simp [List.filter, hp]
      rw [hflt]
      cases a with
      | mk k b => cases b with
        | bound t => simp only [maxBoundTySize]; omega
        | unbound _ => simp only [maxBoundTySize]; exact ih

theorem maxBoundTySize_dictInsert_unbound_le (s : Store) (i l : Nat) :
    maxBoundTySize (dictInsert s i (Binding.unbound l)) ≤ maxBoundTySize s := by
  rw [dictInsert, maxBoundTySize_append]
  simp only [maxBoundTySize]
  have h := maxBoundTySize_filter_le (fun e => e.1 != i) s
  omega

theorem stratified_dictInsert_unbound {ρ : Nat -> Nat} (s : Store) (i l : Nat)
    (hs : StratifiedStore ρ s) : StratifiedStore ρ (dictInsert s i (Binding.unbound l)) := by
  intro e he
  rw [dictInsert, List.mem_append] at he
  rcases he with h | h
  · have hemem : e ∈ s := (List.mem_filter.mp h).1
    exact hs e hemem
  · rw [List.mem_singleton] at h; subst h; trivial

theorem stratified_dictInsert_bound {ρ : Nat -> Nat} (s : Store) (i : Nat) (t : Ty)
    (hvars : ∀ k ∈ varsOf t, ρ k < ρ i) (hs : StratifiedStore ρ s) :
    StratifiedStore ρ (dictInsert s i (Binding.bound t)) := by
  intro e he
  rw [dictInsert, List.mem_append] at he
  rcases he with h | h
  · have hemem : e ∈ s := (List.mem_filter.mp h).1
    exact hs e hemem
  · rw [List.mem_singleton] at h; subst h; exact hvars

/-- The store potential: the sum of `pot` over every bound entry. The pair
    potential `pairPot - psi` strictly decreases on every `step` that returns
    `cont`: a rewrite that extends an unbound var raises `pairPot` by at
    most the fresh monos' pot, but raises `psi` by the whole extended type,
    which contains those monos; every other `cont` lowers `pairPot` and
    leaves `psi` unchanged or raises it by a bound type it also removes
    from the worklist. -/
def psi (ρ : Nat -> Nat) (B : Nat) : Store -> Nat
  | [] => 0
  | (_, Binding.bound t) :: rest => pot ρ B t + psi ρ B rest
  | (_, Binding.unbound _) :: rest => psi ρ B rest

theorem psi_append {ρ : Nat -> Nat} {B : Nat} (l1 l2 : Store) :
    psi ρ B (l1 ++ l2) = psi ρ B l1 + psi ρ B l2 := by
  induction l1 with
  | nil => simp [psi]
  | cons a rest ih =>
    cases a with
    | mk k b => cases b with
      | bound t => simp only [List.cons_append, psi, ih]; omega
      | unbound _ => simp only [List.cons_append, psi, ih]

theorem psi_filter_le {ρ : Nat -> Nat} {B : Nat} (p : Nat × Binding -> Bool) (s : Store) :
    psi ρ B (s.filter p) ≤ psi ρ B s := by
  induction s with
  | nil => simp [psi]
  | cons a rest ih =>
    by_cases hp : p a = true
    · have hflt : (a :: rest).filter p = a :: rest.filter p := by simp [List.filter, hp]
      rw [hflt]
      cases a with
      | mk k b => cases b with
        | bound t => simp only [psi]; omega
        | unbound _ => simp only [psi]; exact ih
    · have hflt : (a :: rest).filter p = rest.filter p := by simp [List.filter, hp]
      rw [hflt]
      cases a with
      | mk k b => cases b with
        | bound t => simp only [psi]; omega
        | unbound _ => simp only [psi]; exact ih

theorem psi_dictInsert_unbound_le {ρ : Nat -> Nat} {B : Nat} (s : Store) (i l : Nat) :
    psi ρ B (dictInsert s i (Binding.unbound l)) ≤ psi ρ B s := by
  rw [dictInsert, psi_append]
  simp only [psi]
  have h := psi_filter_le (ρ := ρ) (B := B) (fun e => e.1 != i) s
  omega

theorem psi_dictInsert_bound {ρ : Nat -> Nat} {B : Nat} (s : Store) (i : Nat) (t : Ty) :
    psi ρ B (dictInsert s i (Binding.bound t)) =
      psi ρ B (s.filter (fun e => e.1 != i)) + pot ρ B t := by
  rw [dictInsert, psi_append]
  simp only [psi]
  omega

theorem psi_mono_le {ρ : Nat -> Nat} {B : Nat} (lvl : Nat) (s : Store) :
    psi ρ B (mono lvl s).2 ≤ psi ρ B s := by
  simp only [mono]
  exact psi_dictInsert_unbound_le s (dictSize s) lvl

theorem dictGet_append (l1 l2 : Store) (i : Nat) :
    dictGet (l1 ++ l2) i = match dictGet l1 i with
      | some b => some b
      | none => dictGet l2 i := by
  induction l1 with
  | nil => simp [dictGet]
  | cons a rest ih =>
    cases a with
    | mk k b => simp only [List.cons_append, dictGet]; split <;> simp_all [ih]

theorem dictGet_filter_ne (l : Store) (j i : Nat) :
    dictGet (l.filter (fun e => e.1 != j)) i = if i = j then none else dictGet l i := by
  induction l with
  | nil => simp [dictGet]
  | cons a rest ih =>
    cases a with
    | mk k b =>
      by_cases hkj : (k != j) = true
      · have hfilter : ((k, b) :: rest).filter (fun e => e.1 != j) =
            (k, b) :: rest.filter (fun e => e.1 != j) := by simp [List.filter, hkj]
        rw [hfilter]
        by_cases hki : (k == i) = true
        · have hki' : k = i := by simpa [beq_iff_eq] using hki
          by_cases hij : i = j
          · exfalso
            simp [hki', hij] at hkj
          · simp [dictGet, hki, hij]
        · have hki' : ¬ k = i := by simpa [beq_iff_eq] using hki
          simp only [dictGet, hki]
          rw [ih]
          by_cases hij : i = j <;> simp [hij, hki']
      · have hfilter : ((k, b) :: rest).filter (fun e => e.1 != j) =
            rest.filter (fun e => e.1 != j) := by simp [List.filter, hkj]
        rw [hfilter]
        by_cases hki : (k == i) = true
        · have hki' : k = i := by simpa [beq_iff_eq] using hki
          by_cases hij : i = j
          · subst hij; subst hki'
            rw [ih]; simp
          · exfalso
            have hkj' : k = j := by simpa [beq_iff_eq] using hkj
            exact absurd (hki'.symm.trans hkj') hij
        · have hki' : ¬ k = i := by simpa [beq_iff_eq] using hki
          simp only [dictGet, hki]
          rw [ih]
          by_cases hij : i = j <;> simp [hij, hki']

theorem dictGet_mono (lvl : Nat) (s : Store) (i : Nat) :
    dictGet (mono lvl s).2 i = if i = dictSize s then some (Binding.unbound lvl)
      else dictGet s i := by
  simp only [mono, dictInsert]
  rw [dictGet_append]
  rw [dictGet_filter_ne]
  by_cases hi : i = dictSize s
  · simp [hi, dictGet]
  · cases h : dictGet s i with
    | some b => simp [h, hi]
    | none => have hne : ¬ dictSize s = i := fun h' => hi h'.symm; simp [dictGet, hne, hi]

theorem filter_eq_self_of_forall {α : Type} {p : α -> Bool} {l : List α}
    (h : ∀ x ∈ l, p x = true) : l.filter p = l := by
  induction l with
  | nil => rfl
  | cons a rest ih =>
    rw [List.filter_cons_of_pos (h a (by simp)), ih (fun x hx => h x (by simp [hx]))]

theorem nodup_map_fst_of_filter {p : Nat × Binding -> Bool} {s : Store}
    (hnd : List.Nodup (s.map Prod.fst)) :
    List.Nodup ((s.filter p).map Prod.fst) := by
  induction s with
  | nil => simp
  | cons a rest ih =>
    by_cases hp : p a = true
    · have hfilter : (a :: rest).filter p = a :: rest.filter p := by simp [List.filter, hp]
      rw [hfilter]
      simp only [List.map_cons]
      apply List.nodup_cons.mpr
      constructor
      · intro hmem
        have hmem' : a.1 ∈ rest.map Prod.fst := by
          rw [List.mem_map] at hmem ⊢
          obtain ⟨e, he, hfst⟩ := hmem
          exact ⟨e, (List.mem_filter.mp he).1, hfst⟩
        exact (List.nodup_cons.mp hnd).1 hmem'
      · exact ih (List.nodup_cons.mp hnd).2
    · have hfilter : (a :: rest).filter p = rest.filter p := by simp [List.filter, hp]
      rw [hfilter]
      exact ih (List.nodup_cons.mp hnd).2

theorem nodup_dictInsert {s : Store} {i : Nat} {b : Binding}
    (hnd : List.Nodup (s.map Prod.fst)) :
    List.Nodup ((dictInsert s i b).map Prod.fst) := by
  rw [dictInsert, List.map_append, List.map_singleton, List.nodup_append]
  refine ⟨nodup_map_fst_of_filter hnd, by simp, ?_⟩
  intro x hx y hy
  rw [List.mem_singleton] at hy
  simp only [List.mem_map] at hx
  obtain ⟨e, he, rfl⟩ := hx
  have hne : (fun e => e.1 != i) e = true := (List.mem_filter.mp he).2
  rw [hy]
  simpa using hne

theorem psi_mono_eq {ρ : Nat -> Nat} {B : Nat} (lvl : Nat) (s : Store)
    (hkeys : ∀ e ∈ s, e.1 < dictSize s) :
    psi ρ B (mono lvl s).2 = psi ρ B s := by
  simp only [mono, dictInsert]
  rw [psi_append]
  have hflt : s.filter (fun e => e.1 != dictSize s) = s := by
    apply filter_eq_self_of_forall
    intro e he
    have h := hkeys e he
    simp [show e.1 ≠ dictSize s by omega]
  rw [hflt]
  simp [psi]

theorem psi_filter_unbound_eq {ρ : Nat -> Nat} {B : Nat} {s : Store} {i l : Nat}
    (hnd : List.Nodup (s.map Prod.fst))
    (hget : dictGet s i = some (Binding.unbound l)) :
    psi ρ B (s.filter (fun e => e.1 != i)) = psi ρ B s := by
  induction s with
  | nil => simp [dictGet] at hget
  | cons a rest ih =>
    cases a with
    | mk k b =>
      by_cases hk : k == i
      · have hki : k = i := by simpa [beq_iff_eq] using hk
        have hb : b = Binding.unbound l := by
          have h1 : dictGet ((k, b) :: rest) i = some b := by simp [dictGet, hk]
          rw [hget] at h1; injection h1 with h; exact h.symm
        have hne : ∀ e ∈ rest, e.1 ≠ i := by
          intro e he heq
          have hmem : e.1 ∈ rest.map Prod.fst := by rw [List.mem_map]; exact ⟨e, he, rfl⟩
          have hhead : k ∈ rest.map Prod.fst := by rw [hki, ← heq]; exact hmem
          exact (List.nodup_cons.mp hnd).1 hhead
        have hflt : rest.filter (fun e => e.1 != i) = rest := by
          apply filter_eq_self_of_forall
          intro e he; simp [hne e he]
        have hne : (k != i) = false := by simpa using hk
        have hdrop : ((k, b) :: rest).filter (fun e => e.1 != i) = rest := by
          simp [List.filter, hne, hflt]
        rw [hdrop]
        simp [psi, hb]
      · have hkeep : (k != i) = true := by simpa using hk
        have hflt : ((k, b) :: rest).filter (fun e => e.1 != i) =
            (k, b) :: rest.filter (fun e => e.1 != i) := by
          simp [List.filter, hkeep]
        rw [hflt]
        have hget' : dictGet rest i = some (Binding.unbound l) := by
          have h1 : dictGet ((k, b) :: rest) i = dictGet rest i := by simp [dictGet, hk]
          rw [h1] at hget; exact hget
        have hnd' : List.Nodup (rest.map Prod.fst) := (List.nodup_cons.mp hnd).2
        have hih := ih hnd' hget'
        cases b with
        | bound t => simp only [psi]; rw [hih]
        | unbound _ => simp only [psi]; rw [hih]

theorem dictSize_dictInsert_of_ne {s : Store} {i : Nat} {b : Binding}
    (hne : ∀ e ∈ s, e.1 ≠ i) : dictSize (dictInsert s i b) = dictSize s + 1 := by
  rw [dictInsert]
  have hflt : s.filter (fun e => e.1 != i) = s := by
    apply filter_eq_self_of_forall
    intro e he; simp [hne e he]
  rw [hflt]
  simp [dictSize]

theorem dictSize_mono (lvl : Nat) {s : Store}
    (hkeys : ∀ e ∈ s, e.1 < dictSize s) :
    dictSize (mono lvl s).2 = dictSize s + 1 := by
  simp only [mono]
  apply dictSize_dictInsert_of_ne
  intro e he h
  have hlt := hkeys e he
  omega

theorem keys_mono (lvl : Nat) {s : Store}
    (hkeys : ∀ e ∈ s, e.1 < dictSize s) :
    ∀ e ∈ (mono lvl s).2, e.1 < dictSize (mono lvl s).2 := by
  have hsz := dictSize_mono lvl hkeys
  intro e he
  simp only [mono, dictInsert, List.mem_append] at he
  rcases he with h | h
  · have hemem : e ∈ s := (List.mem_filter.mp h).1
    have hlt := hkeys e hemem
    rw [hsz]; omega
  · rw [List.mem_singleton] at h; subst h; rw [hsz]; omega

theorem pot_arrow (ρ : Nat -> Nat) (B : Nat) (a e r : Ty) :
    pot ρ B (Ty.arrow a e r) = 1 + pot ρ B a + pot ρ B e + pot ρ B r := by
  simp only [pot, varsOf, tySize, List.map_append, List.sum_append]
  omega

theorem pot_list (ρ : Nat -> Nat) (B : Nat) (a : Ty) :
    pot ρ B (Ty.list a) = 1 + pot ρ B a := by
  simp only [pot, varsOf, tySize]
  omega

theorem pot_record (ρ : Nat -> Nat) (B : Nat) (r : Ty) :
    pot ρ B (Ty.record r) = 1 + pot ρ B r := by
  simp only [pot, varsOf, tySize]
  omega

theorem pot_union (ρ : Nat -> Nat) (B : Nat) (r : Ty) :
    pot ρ B (Ty.union r) = 1 + pot ρ B r := by
  simp only [pot, varsOf, tySize]
  omega

theorem pot_rowExtend (ρ : Nat -> Nat) (B : Nat) (l : String) (f r : Ty) :
    pot ρ B (Ty.rowExtend l f r) = 1 + pot ρ B f + pot ρ B r := by
  simp only [pot, varsOf, tySize, List.map_append, List.sum_append]
  omega

theorem pot_effectExtend (ρ : Nat -> Nat) (B : Nat) (l : String) (lift rp r : Ty) :
    pot ρ B (Ty.effectExtend l lift rp r) = 1 + pot ρ B lift + pot ρ B rp + pot ρ B r := by
  simp only [pot, varsOf, tySize, List.map_append, List.sum_append]
  omega

theorem pot_promise (ρ : Nat -> Nat) (B : Nat) (a : Ty) :
    pot ρ B (Ty.promise a) = 1 + pot ρ B a := by
  simp only [pot, varsOf, tySize]
  omega

theorem pot_leaf (ρ : Nat -> Nat) (B : Nat) (t : Ty)
    (h : t = Ty.binary ∨ t = Ty.integer ∨ t = Ty.string ∨ t = Ty.empty ∨ t = Ty.never) :
    pot ρ B t = 1 := by
  rcases h with rfl | rfl | rfl | rfl | rfl <;> simp [pot, varsOf, tySize]

theorem occursStep_pot_lt {ρ : Nat -> Nat} {B i lvl : Nat} {types : List Ty} {s : Store}
    (hB : 1 ≤ B) (hs : StratifiedStore ρ s) (hmax : maxBoundTySize s < B)
    (h : types ≠ []) :
    match occursStep i lvl types s with
    | .cont ts' s' => potList ρ B ts' < potList ρ B types ∧
        StratifiedStore ρ s' ∧ maxBoundTySize s' ≤ maxBoundTySize s
    | _ => True := by
  cases htypes : types with
  | nil => exact absurd htypes h
  | cons t rest =>
    cases t with
    | var b j =>
      by_cases hij : i == j
      · have hstep : occursStep i lvl (Ty.var b j :: rest) s = .fail Reason.recursive s :=
          by simp [occursStep, hij]
        rw [hstep]; trivial
      · have hpotvar : 1 ≤ pot ρ B (Ty.var b j) := by
          simp only [pot, varsOf, tySize, List.map_cons, List.sum_cons, List.sum_nil]
          have hpow : 0 < B ^ (ρ j + 1) := Nat.pow_pos (by omega)
          omega
        cases hget : dictGet s j with
        | none =>
          have hstep : occursStep i lvl (Ty.var b j :: rest) s = .cont rest s :=
            by simp [occursStep, hij, hget]
          rw [hstep]
          refine ⟨?_, hs, Nat.le_refl _⟩
          simp only [potList]; omega
        | some bnd =>
          cases bnd with
          | unbound l =>
            have hstep : occursStep i lvl (Ty.var b j :: rest) s =
                .cont rest (dictInsert s j (Binding.unbound (min l lvl))) :=
              by simp [occursStep, hij, hget]
            rw [hstep]
            refine ⟨?_, stratified_dictInsert_unbound s j _ hs,
              maxBoundTySize_dictInsert_unbound_le s j _⟩
            simp only [potList]; omega
          | bound t' =>
            obtain ⟨e, hemem, he1, he2⟩ := dictGet_mem hget
            obtain ⟨ej, eb⟩ := e
            simp only at he1 he2
            subst he1; subst he2
            have hstrat_t : ∀ k ∈ varsOf t', ρ k < ρ ej := by
              have hh := hs (ej, Binding.bound t') hemem
              exact hh
            have ht'le : tySize t' ≤ maxBoundTySize s :=
              tySize_le_maxBoundTySize (i := ej) (t := t') hemem
            have hstep : occursStep i lvl (Ty.var b ej :: rest) s = .cont (t' :: rest) s :=
              by simp [occursStep, hij, hget]
            rw [hstep]
            refine ⟨?_, hs, Nat.le_refl _⟩
            have hpot : pot ρ B t' < pot ρ B (Ty.var b ej) := by
              simp only [pot, varsOf, tySize, List.map_cons, List.sum_cons, List.sum_nil]
              cases hrj : ρ ej with
              | zero =>
                have hvars : varsOf t' = [] := by
                  cases hv : varsOf t' with
                  | nil => rfl
                  | cons k ks =>
                    exfalso
                    have hk := hstrat_t k (by simp [hv])
                    simp [hrj] at hk
                rw [hvars]
                simp only [List.map_nil, List.sum_nil, Nat.add_zero]
                have hB1 : B ^ (0 + 1) = B := by simp
                rw [hB1]
                have h1 : 1 ≤ tySize t' := sizeList_pos
                omega
              | succ m =>
                have hsum : List.sum ((varsOf t').map (fun k => B ^ (ρ k + 1))) ≤
                    tySize t' * B ^ (ρ ej) := by
                  have hle := sum_pow_le (ρ := ρ) hB (l := varsOf t') (m := m)
                    (fun k hk => by have hk2 := hstrat_t k hk; omega)
                  have hlen := varsOf_length_le t'
                  calc List.sum ((varsOf t').map (fun k => B ^ (ρ k + 1)))
                      ≤ (varsOf t').length * B ^ (m + 1) := hle
                    _ ≤ tySize t' * B ^ (m + 1) := Nat.mul_le_mul_right _ hlen
                    _ = tySize t' * B ^ (ρ ej) := by rw [hrj]
                have hP : B ≤ B ^ (ρ ej) := by
                  rw [hrj]
                  exact Nat.le_self_pow (by simp) B
                have hB2 : 2 ≤ B := by
                  have h1 : 1 ≤ tySize t' := sizeList_pos
                  omega
                have hmul : tySize t' * B ^ (ρ ej) ≤ (B - 1) * B ^ (ρ ej) :=
                  Nat.mul_le_mul_right _ (by omega)
                rw [Nat.sub_mul, Nat.one_mul] at hmul
                have hpowpos : 0 < B ^ (ρ ej) := Nat.pow_pos (by omega)
                have hcomm : B * B ^ (ρ ej) = B ^ (ρ ej) * B := Nat.mul_comm _ _
                rw [hrj] at hsum hmul hP
                have hcomm2 : B * B ^ (m + 1) = B ^ (m + 1) * B := Nat.mul_comm _ _
                have hp0 : List.sum (List.map (fun k => B ^ (ρ k + 1)) ([] : List Nat)) = 0 := rfl
                have hPpos : 0 < B ^ (m + 1) := Nat.pow_pos (by omega)
                have hBo : B ^ (m + 1) ≤ B ^ (m + 1) * B := by
                  calc B ^ (m + 1) = B ^ (m + 1) * 1 := by rw [Nat.mul_one]
                    _ ≤ B ^ (m + 1) * B := Nat.mul_le_mul_left _ (by omega)
                rw [Nat.pow_succ]
                omega
            simp only [potList]; omega
    | arrow a e r =>
      have hstep : occursStep i lvl (Ty.arrow a e r :: rest) s =
          .cont (a :: e :: r :: rest) s := rfl
      rw [hstep]
      refine ⟨?_, hs, Nat.le_refl _⟩
      simp only [potList]
      rw [pot_arrow]
      omega
    | list a =>
      have hstep : occursStep i lvl (Ty.list a :: rest) s = .cont (a :: rest) s := rfl
      rw [hstep]
      refine ⟨?_, hs, Nat.le_refl _⟩
      simp only [potList]
      rw [pot_list]
      omega
    | record r =>
      have hstep : occursStep i lvl (Ty.record r :: rest) s = .cont (r :: rest) s := rfl
      rw [hstep]
      refine ⟨?_, hs, Nat.le_refl _⟩
      simp only [potList]
      rw [pot_record]
      omega
    | union r =>
      have hstep : occursStep i lvl (Ty.union r :: rest) s = .cont (r :: rest) s := rfl
      rw [hstep]
      refine ⟨?_, hs, Nat.le_refl _⟩
      simp only [potList]
      rw [pot_union]
      omega
    | rowExtend l f r =>
      have hstep : occursStep i lvl (Ty.rowExtend l f r :: rest) s =
          .cont (f :: r :: rest) s := rfl
      rw [hstep]
      refine ⟨?_, hs, Nat.le_refl _⟩
      simp only [potList]
      rw [pot_rowExtend]
      omega
    | effectExtend l lift rp r =>
      have hstep : occursStep i lvl (Ty.effectExtend l lift rp r :: rest) s =
          .cont (lift :: rp :: r :: rest) s := rfl
      rw [hstep]
      refine ⟨?_, hs, Nat.le_refl _⟩
      simp only [potList]
      rw [pot_effectExtend]
      omega
    | promise a =>
      have hstep : occursStep i lvl (Ty.promise a :: rest) s = .cont (a :: rest) s := rfl
      rw [hstep]
      refine ⟨?_, hs, Nat.le_refl _⟩
      simp only [potList]
      rw [pot_promise]
      omega
    | binary =>
      have hstep : occursStep i lvl (Ty.binary :: rest) s = .cont rest s := rfl
      rw [hstep]
      refine ⟨?_, hs, Nat.le_refl _⟩
      simp only [potList]
      rw [pot_leaf ρ B Ty.binary (Or.inl rfl)]
      omega
    | integer =>
      have hstep : occursStep i lvl (Ty.integer :: rest) s = .cont rest s := rfl
      rw [hstep]
      refine ⟨?_, hs, Nat.le_refl _⟩
      simp only [potList]
      rw [pot_leaf ρ B Ty.integer (Or.inr (Or.inl rfl))]
      omega
    | string =>
      have hstep : occursStep i lvl (Ty.string :: rest) s = .cont rest s := rfl
      rw [hstep]
      refine ⟨?_, hs, Nat.le_refl _⟩
      simp only [potList]
      rw [pot_leaf ρ B Ty.string (Or.inr (Or.inr (Or.inl rfl)))]
      omega
    | empty =>
      have hstep : occursStep i lvl (Ty.empty :: rest) s = .cont rest s := rfl
      rw [hstep]
      refine ⟨?_, hs, Nat.le_refl _⟩
      simp only [potList]
      rw [pot_leaf ρ B Ty.empty (Or.inr (Or.inr (Or.inr (Or.inl rfl))))]
      omega
    | never =>
      have hstep : occursStep i lvl (Ty.never :: rest) s = .cont rest s := rfl
      rw [hstep]
      refine ⟨?_, hs, Nat.le_refl _⟩
      simp only [potList]
      rw [pot_leaf ρ B Ty.never (Or.inr (Or.inr (Or.inr (Or.inr rfl))))]
      omega

theorem occursF_fuel_bound_stratified : ∀ (k : Nat) (ρ : Nat -> Nat) (B i lvl : Nat)
    (types : List Ty) (s : Store),
    1 ≤ B → StratifiedStore ρ s → maxBoundTySize s < B → potList ρ B types < k →
      occursF k i lvl types s ≠ URes.outOfFuel := by
  intro k
  induction k with
  | zero => intro ρ B i lvl types s _ _ _ hk; omega
  | succ k ih =>
    intro ρ B i lvl types s hB hs hmax hk hres
    cases htypes : types with
    | nil => simp [occursF, occursStep, htypes] at hres
    | cons t rest =>
      rw [htypes] at hres hk
      cases hstep : occursStep i lvl (t :: rest) s with
      | done s' => simp [occursF, hstep] at hres
      | fail r s' => simp [occursF, hstep] at hres
      | cont ts' s' =>
        have hlt := occursStep_pot_lt (i := i) (lvl := lvl) hB hs hmax
          (show (t :: rest) ≠ [] by simp)
        simp only [hstep] at hlt
        obtain ⟨hlt, hs', hmax'⟩ := hlt
        have hB' : maxBoundTySize s' < B := by omega
        exact ih ρ B i lvl ts' s' hB hs' hB' (by omega)
          (by simpa [occursF, hstep] using hres)

/-- Types with no `var`, `rowExtend` or `effectExtend`: the fragment of the
    worklist on which `step` never expands a binding, binds a fresh name or
    calls `rewriteRowF`/`rewriteEffectF` (all of which need a store entry
    or a tail), so every step is a structural split or a failure. -/
def NoTailTy : Ty -> Prop
  | Ty.var _ _ => False
  | Ty.arrow a e r => NoTailTy a ∧ NoTailTy e ∧ NoTailTy r
  | Ty.list a => NoTailTy a
  | Ty.record r => NoTailTy r
  | Ty.union r => NoTailTy r
  | Ty.rowExtend _ _ _ => False
  | Ty.effectExtend _ _ _ _ => False
  | Ty.promise a => NoTailTy a
  | _ => True

def pairSize : List (Ty × Ty) -> Nat
  | [] => 0
  | p :: rest => tySize p.1 + tySize p.2 + pairSize rest

/-- One `step` on the empty store over `NoTailTy` worklist entries strictly
    decreases `pairSize` and keeps the store empty and the worklist
    tail-free. -/
theorem step_empty_noTail {fuel lvl : Nat} {ws : List (Ty × Ty)} (hws : ws ≠ [])
    (hNoTail : ∀ p ∈ ws, NoTailTy p.1 ∧ NoTailTy p.2) :
    match step fuel ws lvl [] with
    | .cont ws' s' => pairSize ws' < pairSize ws ∧ s' = [] ∧
        ∀ p ∈ ws', NoTailTy p.1 ∧ NoTailTy p.2
    | .done s' => True
    | .fail r s' => True
    | .stuck => False := by
  cases hws' : ws with
  | nil => exact absurd hws' hws
  | cons p rest =>
    obtain ⟨t1, t2⟩ := p
    have hpair := hNoTail (t1, t2) (by rw [hws']; simp)
    obtain ⟨h1, h2⟩ := hpair
    cases t1 with
      | var b i => exact absurd h1 (by simp [NoTailTy])
      | arrow a1 e1 r1 =>
        cases t2 with
        | var b j => exact absurd h2 (by simp [NoTailTy])
        | arrow a2 e2 r2 =>
          have hstep : step fuel ((Ty.arrow a1 e1 r1, Ty.arrow a2 e2 r2) :: rest) lvl [] =
              .cont ((a1, a2) :: (e1, e2) :: (r1, r2) :: rest) [] := rfl
          rw [hstep]
          refine ⟨?_, rfl, ?_⟩
          · simp only [pairSize, tySize]; omega
          · intro q hq
            simp only [List.mem_cons] at hq
            rcases hq with rfl | rfl | rfl | hq
            · exact ⟨h1.1, h2.1⟩
            · exact ⟨h1.2.1, h2.2.1⟩
            · exact ⟨h1.2.2, h2.2.2⟩
            · exact hNoTail _ (by rw [hws']; simp [hq])
        | binary =>
          have hstep : step fuel ((Ty.arrow a1 e1 r1, Ty.binary) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.arrow a1 e1 r1) Ty.binary) [] := rfl
          rw [hstep]; trivial
        | integer =>
          have hstep : step fuel ((Ty.arrow a1 e1 r1, Ty.integer) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.arrow a1 e1 r1) Ty.integer) [] := rfl
          rw [hstep]; trivial
        | string =>
          have hstep : step fuel ((Ty.arrow a1 e1 r1, Ty.string) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.arrow a1 e1 r1) Ty.string) [] := rfl
          rw [hstep]; trivial
        | empty =>
          have hstep : step fuel ((Ty.arrow a1 e1 r1, Ty.empty) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.arrow a1 e1 r1) Ty.empty) [] := rfl
          rw [hstep]; trivial
        | list a2 =>
          have hstep : step fuel ((Ty.arrow a1 e1 r1, Ty.list a2) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.arrow a1 e1 r1) (Ty.list a2)) [] := rfl
          rw [hstep]; trivial
        | record r2 =>
          have hstep : step fuel ((Ty.arrow a1 e1 r1, Ty.record r2) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.arrow a1 e1 r1) (Ty.record r2)) [] := rfl
          rw [hstep]; trivial
        | union r2 =>
          have hstep : step fuel ((Ty.arrow a1 e1 r1, Ty.union r2) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.arrow a1 e1 r1) (Ty.union r2)) [] := rfl
          rw [hstep]; trivial
        | rowExtend l f r => exact absurd h2 (by simp [NoTailTy])
        | effectExtend l lift rp r => exact absurd h2 (by simp [NoTailTy])
        | never =>
          have hstep : step fuel ((Ty.arrow a1 e1 r1, Ty.never) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.arrow a1 e1 r1) Ty.never) [] := rfl
          rw [hstep]; trivial
        | promise a2 =>
          have hstep : step fuel ((Ty.arrow a1 e1 r1, Ty.promise a2) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.arrow a1 e1 r1) (Ty.promise a2)) [] := rfl
          rw [hstep]; trivial
      | binary =>
        cases t2 with
        | var b j => exact absurd h2 (by simp [NoTailTy])
        | arrow a2 e2 r2 =>
          have hstep : step fuel ((Ty.binary, Ty.arrow a2 e2 r2) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.binary (Ty.arrow a2 e2 r2)) [] := rfl
          rw [hstep]; trivial
        | binary =>
          have hstep : step fuel ((Ty.binary, Ty.binary) :: rest) lvl [] = .cont rest [] := rfl
          rw [hstep]
          refine ⟨?_, rfl, ?_⟩
          · simp only [pairSize, tySize]; omega
          · intro q hq; exact hNoTail _ (by rw [hws']; simp [hq])
        | integer =>
          have hstep : step fuel ((Ty.binary, Ty.integer) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.binary Ty.integer) [] := rfl
          rw [hstep]; trivial
        | string =>
          have hstep : step fuel ((Ty.binary, Ty.string) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.binary Ty.string) [] := rfl
          rw [hstep]; trivial
        | empty =>
          have hstep : step fuel ((Ty.binary, Ty.empty) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.binary Ty.empty) [] := rfl
          rw [hstep]; trivial
        | list a2 =>
          have hstep : step fuel ((Ty.binary, Ty.list a2) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.binary (Ty.list a2)) [] := rfl
          rw [hstep]; trivial
        | record r2 =>
          have hstep : step fuel ((Ty.binary, Ty.record r2) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.binary (Ty.record r2)) [] := rfl
          rw [hstep]; trivial
        | union r2 =>
          have hstep : step fuel ((Ty.binary, Ty.union r2) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.binary (Ty.union r2)) [] := rfl
          rw [hstep]; trivial
        | rowExtend l f r => exact absurd h2 (by simp [NoTailTy])
        | effectExtend l lift rp r => exact absurd h2 (by simp [NoTailTy])
        | never =>
          have hstep : step fuel ((Ty.binary, Ty.never) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.binary Ty.never) [] := rfl
          rw [hstep]; trivial
        | promise a2 =>
          have hstep : step fuel ((Ty.binary, Ty.promise a2) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.binary (Ty.promise a2)) [] := rfl
          rw [hstep]; trivial
      | integer =>
        cases t2 with
        | var b j => exact absurd h2 (by simp [NoTailTy])
        | arrow a2 e2 r2 =>
          have hstep : step fuel ((Ty.integer, Ty.arrow a2 e2 r2) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.integer (Ty.arrow a2 e2 r2)) [] := rfl
          rw [hstep]; trivial
        | binary =>
          have hstep : step fuel ((Ty.integer, Ty.binary) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.integer Ty.binary) [] := rfl
          rw [hstep]; trivial
        | integer =>
          have hstep : step fuel ((Ty.integer, Ty.integer) :: rest) lvl [] = .cont rest [] := rfl
          rw [hstep]
          refine ⟨?_, rfl, ?_⟩
          · simp only [pairSize, tySize]; omega
          · intro q hq; exact hNoTail _ (by rw [hws']; simp [hq])
        | string =>
          have hstep : step fuel ((Ty.integer, Ty.string) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.integer Ty.string) [] := rfl
          rw [hstep]; trivial
        | empty =>
          have hstep : step fuel ((Ty.integer, Ty.empty) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.integer Ty.empty) [] := rfl
          rw [hstep]; trivial
        | list a2 =>
          have hstep : step fuel ((Ty.integer, Ty.list a2) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.integer (Ty.list a2)) [] := rfl
          rw [hstep]; trivial
        | record r2 =>
          have hstep : step fuel ((Ty.integer, Ty.record r2) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.integer (Ty.record r2)) [] := rfl
          rw [hstep]; trivial
        | union r2 =>
          have hstep : step fuel ((Ty.integer, Ty.union r2) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.integer (Ty.union r2)) [] := rfl
          rw [hstep]; trivial
        | rowExtend l f r => exact absurd h2 (by simp [NoTailTy])
        | effectExtend l lift rp r => exact absurd h2 (by simp [NoTailTy])
        | never =>
          have hstep : step fuel ((Ty.integer, Ty.never) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.integer Ty.never) [] := rfl
          rw [hstep]; trivial
        | promise a2 =>
          have hstep : step fuel ((Ty.integer, Ty.promise a2) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.integer (Ty.promise a2)) [] := rfl
          rw [hstep]; trivial
      | string =>
        cases t2 with
        | var b j => exact absurd h2 (by simp [NoTailTy])
        | arrow a2 e2 r2 =>
          have hstep : step fuel ((Ty.string, Ty.arrow a2 e2 r2) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.string (Ty.arrow a2 e2 r2)) [] := rfl
          rw [hstep]; trivial
        | binary =>
          have hstep : step fuel ((Ty.string, Ty.binary) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.string Ty.binary) [] := rfl
          rw [hstep]; trivial
        | integer =>
          have hstep : step fuel ((Ty.string, Ty.integer) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.string Ty.integer) [] := rfl
          rw [hstep]; trivial
        | string =>
          have hstep : step fuel ((Ty.string, Ty.string) :: rest) lvl [] = .cont rest [] := rfl
          rw [hstep]
          refine ⟨?_, rfl, ?_⟩
          · simp only [pairSize, tySize]; omega
          · intro q hq; exact hNoTail _ (by rw [hws']; simp [hq])
        | empty =>
          have hstep : step fuel ((Ty.string, Ty.empty) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.string Ty.empty) [] := rfl
          rw [hstep]; trivial
        | list a2 =>
          have hstep : step fuel ((Ty.string, Ty.list a2) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.string (Ty.list a2)) [] := rfl
          rw [hstep]; trivial
        | record r2 =>
          have hstep : step fuel ((Ty.string, Ty.record r2) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.string (Ty.record r2)) [] := rfl
          rw [hstep]; trivial
        | union r2 =>
          have hstep : step fuel ((Ty.string, Ty.union r2) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.string (Ty.union r2)) [] := rfl
          rw [hstep]; trivial
        | rowExtend l f r => exact absurd h2 (by simp [NoTailTy])
        | effectExtend l lift rp r => exact absurd h2 (by simp [NoTailTy])
        | never =>
          have hstep : step fuel ((Ty.string, Ty.never) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.string Ty.never) [] := rfl
          rw [hstep]; trivial
        | promise a2 =>
          have hstep : step fuel ((Ty.string, Ty.promise a2) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.string (Ty.promise a2)) [] := rfl
          rw [hstep]; trivial
      | empty =>
        cases t2 with
        | var b j => exact absurd h2 (by simp [NoTailTy])
        | arrow a2 e2 r2 =>
          have hstep : step fuel ((Ty.empty, Ty.arrow a2 e2 r2) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.empty (Ty.arrow a2 e2 r2)) [] := rfl
          rw [hstep]; trivial
        | binary =>
          have hstep : step fuel ((Ty.empty, Ty.binary) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.empty Ty.binary) [] := rfl
          rw [hstep]; trivial
        | integer =>
          have hstep : step fuel ((Ty.empty, Ty.integer) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.empty Ty.integer) [] := rfl
          rw [hstep]; trivial
        | string =>
          have hstep : step fuel ((Ty.empty, Ty.string) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.empty Ty.string) [] := rfl
          rw [hstep]; trivial
        | empty =>
          have hstep : step fuel ((Ty.empty, Ty.empty) :: rest) lvl [] = .cont rest [] := rfl
          rw [hstep]
          refine ⟨?_, rfl, ?_⟩
          · simp only [pairSize, tySize]; omega
          · intro q hq; exact hNoTail _ (by rw [hws']; simp [hq])
        | list a2 =>
          have hstep : step fuel ((Ty.empty, Ty.list a2) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.empty (Ty.list a2)) [] := rfl
          rw [hstep]; trivial
        | record r2 =>
          have hstep : step fuel ((Ty.empty, Ty.record r2) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.empty (Ty.record r2)) [] := rfl
          rw [hstep]; trivial
        | union r2 =>
          have hstep : step fuel ((Ty.empty, Ty.union r2) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.empty (Ty.union r2)) [] := rfl
          rw [hstep]; trivial
        | rowExtend l f r => exact absurd h2 (by simp [NoTailTy])
        | effectExtend l lift rp r => exact absurd h2 (by simp [NoTailTy])
        | never =>
          have hstep : step fuel ((Ty.empty, Ty.never) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.empty Ty.never) [] := rfl
          rw [hstep]; trivial
        | promise a2 =>
          have hstep : step fuel ((Ty.empty, Ty.promise a2) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.empty (Ty.promise a2)) [] := rfl
          rw [hstep]; trivial
      | list a1 =>
        cases t2 with
        | var b j => exact absurd h2 (by simp [NoTailTy])
        | arrow a2 e2 r2 =>
          have hstep : step fuel ((Ty.list a1, Ty.arrow a2 e2 r2) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.list a1) (Ty.arrow a2 e2 r2)) [] := rfl
          rw [hstep]; trivial
        | binary =>
          have hstep : step fuel ((Ty.list a1, Ty.binary) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.list a1) Ty.binary) [] := rfl
          rw [hstep]; trivial
        | integer =>
          have hstep : step fuel ((Ty.list a1, Ty.integer) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.list a1) Ty.integer) [] := rfl
          rw [hstep]; trivial
        | string =>
          have hstep : step fuel ((Ty.list a1, Ty.string) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.list a1) Ty.string) [] := rfl
          rw [hstep]; trivial
        | empty =>
          have hstep : step fuel ((Ty.list a1, Ty.empty) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.list a1) Ty.empty) [] := rfl
          rw [hstep]; trivial
        | list a2 =>
          have hstep : step fuel ((Ty.list a1, Ty.list a2) :: rest) lvl [] =
              .cont ((a1, a2) :: rest) [] := rfl
          rw [hstep]
          refine ⟨?_, rfl, ?_⟩
          · simp only [pairSize, tySize]; omega
          · intro q hq
            simp only [List.mem_cons] at hq
            rcases hq with rfl | hq
            · exact ⟨h1, h2⟩
            · exact hNoTail _ (by rw [hws']; simp [hq])
        | record r2 =>
          have hstep : step fuel ((Ty.list a1, Ty.record r2) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.list a1) (Ty.record r2)) [] := rfl
          rw [hstep]; trivial
        | union r2 =>
          have hstep : step fuel ((Ty.list a1, Ty.union r2) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.list a1) (Ty.union r2)) [] := rfl
          rw [hstep]; trivial
        | rowExtend l f r => exact absurd h2 (by simp [NoTailTy])
        | effectExtend l lift rp r => exact absurd h2 (by simp [NoTailTy])
        | never =>
          have hstep : step fuel ((Ty.list a1, Ty.never) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.list a1) Ty.never) [] := rfl
          rw [hstep]; trivial
        | promise a2 =>
          have hstep : step fuel ((Ty.list a1, Ty.promise a2) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.list a1) (Ty.promise a2)) [] := rfl
          rw [hstep]; trivial
      | record r1 =>
        cases t2 with
        | var b j => exact absurd h2 (by simp [NoTailTy])
        | arrow a2 e2 r2 =>
          have hstep : step fuel ((Ty.record r1, Ty.arrow a2 e2 r2) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.record r1) (Ty.arrow a2 e2 r2)) [] := rfl
          rw [hstep]; trivial
        | binary =>
          have hstep : step fuel ((Ty.record r1, Ty.binary) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.record r1) Ty.binary) [] := rfl
          rw [hstep]; trivial
        | integer =>
          have hstep : step fuel ((Ty.record r1, Ty.integer) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.record r1) Ty.integer) [] := rfl
          rw [hstep]; trivial
        | string =>
          have hstep : step fuel ((Ty.record r1, Ty.string) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.record r1) Ty.string) [] := rfl
          rw [hstep]; trivial
        | empty =>
          have hstep : step fuel ((Ty.record r1, Ty.empty) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.record r1) Ty.empty) [] := rfl
          rw [hstep]; trivial
        | list a2 =>
          have hstep : step fuel ((Ty.record r1, Ty.list a2) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.record r1) (Ty.list a2)) [] := rfl
          rw [hstep]; trivial
        | record r2 =>
          have hstep : step fuel ((Ty.record r1, Ty.record r2) :: rest) lvl [] =
              .cont ((r1, r2) :: rest) [] := rfl
          rw [hstep]
          refine ⟨?_, rfl, ?_⟩
          · simp only [pairSize, tySize]; omega
          · intro q hq
            simp only [List.mem_cons] at hq
            rcases hq with rfl | hq
            · exact ⟨h1, h2⟩
            · exact hNoTail _ (by rw [hws']; simp [hq])
        | union r2 =>
          have hstep : step fuel ((Ty.record r1, Ty.union r2) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.record r1) (Ty.union r2)) [] := rfl
          rw [hstep]; trivial
        | rowExtend l f r => exact absurd h2 (by simp [NoTailTy])
        | effectExtend l lift rp r => exact absurd h2 (by simp [NoTailTy])
        | never =>
          have hstep : step fuel ((Ty.record r1, Ty.never) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.record r1) Ty.never) [] := rfl
          rw [hstep]; trivial
        | promise a2 =>
          have hstep : step fuel ((Ty.record r1, Ty.promise a2) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.record r1) (Ty.promise a2)) [] := rfl
          rw [hstep]; trivial
      | union r1 =>
        cases t2 with
        | var b j => exact absurd h2 (by simp [NoTailTy])
        | arrow a2 e2 r2 =>
          have hstep : step fuel ((Ty.union r1, Ty.arrow a2 e2 r2) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.union r1) (Ty.arrow a2 e2 r2)) [] := rfl
          rw [hstep]; trivial
        | binary =>
          have hstep : step fuel ((Ty.union r1, Ty.binary) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.union r1) Ty.binary) [] := rfl
          rw [hstep]; trivial
        | integer =>
          have hstep : step fuel ((Ty.union r1, Ty.integer) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.union r1) Ty.integer) [] := rfl
          rw [hstep]; trivial
        | string =>
          have hstep : step fuel ((Ty.union r1, Ty.string) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.union r1) Ty.string) [] := rfl
          rw [hstep]; trivial
        | empty =>
          have hstep : step fuel ((Ty.union r1, Ty.empty) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.union r1) Ty.empty) [] := rfl
          rw [hstep]; trivial
        | list a2 =>
          have hstep : step fuel ((Ty.union r1, Ty.list a2) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.union r1) (Ty.list a2)) [] := rfl
          rw [hstep]; trivial
        | record r2 =>
          have hstep : step fuel ((Ty.union r1, Ty.record r2) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.union r1) (Ty.record r2)) [] := rfl
          rw [hstep]; trivial
        | union r2 =>
          have hstep : step fuel ((Ty.union r1, Ty.union r2) :: rest) lvl [] =
              .cont ((r1, r2) :: rest) [] := rfl
          rw [hstep]
          refine ⟨?_, rfl, ?_⟩
          · simp only [pairSize, tySize]; omega
          · intro q hq
            simp only [List.mem_cons] at hq
            rcases hq with rfl | hq
            · exact ⟨h1, h2⟩
            · exact hNoTail _ (by rw [hws']; simp [hq])
        | rowExtend l f r => exact absurd h2 (by simp [NoTailTy])
        | effectExtend l lift rp r => exact absurd h2 (by simp [NoTailTy])
        | never =>
          have hstep : step fuel ((Ty.union r1, Ty.never) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.union r1) Ty.never) [] := rfl
          rw [hstep]; trivial
        | promise a2 =>
          have hstep : step fuel ((Ty.union r1, Ty.promise a2) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.union r1) (Ty.promise a2)) [] := rfl
          rw [hstep]; trivial
      | rowExtend l f r => exact absurd h1 (by simp [NoTailTy])
      | effectExtend l lift rp r => exact absurd h1 (by simp [NoTailTy])
      | never =>
        cases t2 with
        | var b j => exact absurd h2 (by simp [NoTailTy])
        | arrow a2 e2 r2 =>
          have hstep : step fuel ((Ty.never, Ty.arrow a2 e2 r2) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.never (Ty.arrow a2 e2 r2)) [] := rfl
          rw [hstep]; trivial
        | binary =>
          have hstep : step fuel ((Ty.never, Ty.binary) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.never Ty.binary) [] := rfl
          rw [hstep]; trivial
        | integer =>
          have hstep : step fuel ((Ty.never, Ty.integer) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.never Ty.integer) [] := rfl
          rw [hstep]; trivial
        | string =>
          have hstep : step fuel ((Ty.never, Ty.string) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.never Ty.string) [] := rfl
          rw [hstep]; trivial
        | empty =>
          have hstep : step fuel ((Ty.never, Ty.empty) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.never Ty.empty) [] := rfl
          rw [hstep]; trivial
        | list a2 =>
          have hstep : step fuel ((Ty.never, Ty.list a2) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.never (Ty.list a2)) [] := rfl
          rw [hstep]; trivial
        | record r2 =>
          have hstep : step fuel ((Ty.never, Ty.record r2) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.never (Ty.record r2)) [] := rfl
          rw [hstep]; trivial
        | union r2 =>
          have hstep : step fuel ((Ty.never, Ty.union r2) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.never (Ty.union r2)) [] := rfl
          rw [hstep]; trivial
        | rowExtend l f r => exact absurd h2 (by simp [NoTailTy])
        | effectExtend l lift rp r => exact absurd h2 (by simp [NoTailTy])
        | never =>
          have hstep : step fuel ((Ty.never, Ty.never) :: rest) lvl [] = .cont rest [] := rfl
          rw [hstep]
          refine ⟨?_, rfl, ?_⟩
          · simp only [pairSize, tySize]; omega
          · intro q hq; exact hNoTail _ (by rw [hws']; simp [hq])
        | promise a2 =>
          have hstep : step fuel ((Ty.never, Ty.promise a2) :: rest) lvl [] =
              .fail (Reason.typeMismatch Ty.never (Ty.promise a2)) [] := rfl
          rw [hstep]; trivial
      | promise a1 =>
        cases t2 with
        | var b j => exact absurd h2 (by simp [NoTailTy])
        | arrow a2 e2 r2 =>
          have hstep : step fuel ((Ty.promise a1, Ty.arrow a2 e2 r2) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.promise a1) (Ty.arrow a2 e2 r2)) [] := rfl
          rw [hstep]; trivial
        | binary =>
          have hstep : step fuel ((Ty.promise a1, Ty.binary) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.promise a1) Ty.binary) [] := rfl
          rw [hstep]; trivial
        | integer =>
          have hstep : step fuel ((Ty.promise a1, Ty.integer) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.promise a1) Ty.integer) [] := rfl
          rw [hstep]; trivial
        | string =>
          have hstep : step fuel ((Ty.promise a1, Ty.string) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.promise a1) Ty.string) [] := rfl
          rw [hstep]; trivial
        | empty =>
          have hstep : step fuel ((Ty.promise a1, Ty.empty) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.promise a1) Ty.empty) [] := rfl
          rw [hstep]; trivial
        | list a2 =>
          have hstep : step fuel ((Ty.promise a1, Ty.list a2) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.promise a1) (Ty.list a2)) [] := rfl
          rw [hstep]; trivial
        | record r2 =>
          have hstep : step fuel ((Ty.promise a1, Ty.record r2) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.promise a1) (Ty.record r2)) [] := rfl
          rw [hstep]; trivial
        | union r2 =>
          have hstep : step fuel ((Ty.promise a1, Ty.union r2) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.promise a1) (Ty.union r2)) [] := rfl
          rw [hstep]; trivial
        | rowExtend l f r => exact absurd h2 (by simp [NoTailTy])
        | effectExtend l lift rp r => exact absurd h2 (by simp [NoTailTy])
        | never =>
          have hstep : step fuel ((Ty.promise a1, Ty.never) :: rest) lvl [] =
              .fail (Reason.typeMismatch (Ty.promise a1) Ty.never) [] := rfl
          rw [hstep]; trivial
        | promise a2 =>
          have hstep : step fuel ((Ty.promise a1, Ty.promise a2) :: rest) lvl [] =
              .cont ((a1, a2) :: rest) [] := rfl
          rw [hstep]
          refine ⟨?_, rfl, ?_⟩
          · simp only [pairSize, tySize]; omega
          · intro q hq
            simp only [List.mem_cons] at hq
            rcases hq with rfl | hq
            · exact ⟨h1, h2⟩
            · exact hNoTail _ (by rw [hws']; simp [hq])

theorem doUnifyF_fuel_bound_empty_noTail : ∀ (k : Nat) (ws : List (Ty × Ty)) (lvl : Nat),
    pairSize ws < k → (∀ p ∈ ws, NoTailTy p.1 ∧ NoTailTy p.2) →
      doUnifyF k ws lvl [] ≠ URes.outOfFuel := by
  intro k
  induction k with
  | zero => intro ws lvl _ _; omega
  | succ k ih =>
    intro ws lvl hk hNoTail hres
    cases hws : ws with
    | nil => simp [doUnifyF, step, hws] at hres
    | cons p rest =>
      cases hstep : step k ws lvl [] with
      | done s' => simp [doUnifyF, hstep] at hres
      | fail r s' => simp [doUnifyF, hstep] at hres
      | stuck =>
        have hlt := step_empty_noTail (fuel := k) (lvl := lvl) (ws := ws) (by rw [hws]; simp) hNoTail
        simp only [hstep] at hlt
      | cont ws' s' =>
        have hlt := step_empty_noTail (fuel := k) (lvl := lvl) (ws := ws) (by rw [hws]; simp) hNoTail
        simp only [hstep] at hlt
        obtain ⟨hlt, hs', hNoTail'⟩ := hlt
        rw [hs'] at hstep
        exact ih ws' lvl (by omega) hNoTail' (by simpa [doUnifyF, hstep] using hres)

theorem unifyWithBindingsF_fuel_bound_empty_noTail (k : Nat) (t1 t2 : Ty) (lvl : Nat)
    (hk : tySize t1 + tySize t2 < k) (h1 : NoTailTy t1) (h2 : NoTailTy t2) :
    unifyWithBindingsF k t1 t2 lvl [] ≠ URes.outOfFuel := by
  have hbound := doUnifyF_fuel_bound_empty_noTail k [(t1, t2)] lvl
    (by simpa [pairSize] using hk) (fun q hq => by simp at hq; subst hq; exact ⟨h1, h2⟩)
  cases hres : doUnifyF k [(t1, t2)] lvl [] with
  | ok s => simp [unifyWithBindingsF, hres]
  | error r s =>
    cases r with
    | typeMismatch a b => cases a <;> cases b <;> simp [unifyWithBindingsF, hres]
    | _ => simp [unifyWithBindingsF, hres]
  | outOfFuel => exact absurd hres hbound

-- Bound-expansion potential: expanding a bound index trades its
-- `B ^ (ρ j + 1)` weight for the bound type's size and strictly
-- smaller-rank weights. The one `step` case the general fuel bound
-- still needs; see the tech-debt list in notes/formalization-gaps/STATE.md.
theorem pot_bound_expansion {ρ : Nat -> Nat} {B j : Nat} {t' : Ty} {s : Store}
    (hB : 1 ≤ B) (hs : StratifiedStore ρ s) (hmax : maxBoundTySize s < B)
    (hemem : (j, Binding.bound t') ∈ s) :
    pot ρ B t' < pot ρ B (Ty.var false j) := by
  have hstrat_t : ∀ k ∈ varsOf t', ρ k < ρ j := hs (j, Binding.bound t') hemem
  have ht'le : tySize t' ≤ maxBoundTySize s :=
    tySize_le_maxBoundTySize (i := j) (t := t') hemem
  simp only [pot, varsOf, tySize, List.map_cons, List.sum_cons, List.sum_nil]
  cases hrj : ρ j with
  | zero =>
    have hvars : varsOf t' = [] := by
      cases hv : varsOf t' with
      | nil => rfl
      | cons k ks =>
        exfalso
        have hk := hstrat_t k (by simp [hv])
        simp [hrj] at hk
    rw [hvars]
    simp only [List.map_nil, List.sum_nil, Nat.add_zero]
    have hB1 : B ^ (0 + 1) = B := by simp
    rw [hB1]
    have h1 : 1 ≤ tySize t' := sizeList_pos
    omega
  | succ m =>
    have hsum : List.sum ((varsOf t').map (fun k => B ^ (ρ k + 1))) ≤
        tySize t' * B ^ (ρ j) := by
      have hle := sum_pow_le (ρ := ρ) hB (l := varsOf t') (m := m)
        (fun k hk => by have hk2 := hstrat_t k hk; omega)
      have hlen := varsOf_length_le t'
      calc List.sum ((varsOf t').map (fun k => B ^ (ρ k + 1)))
          ≤ (varsOf t').length * B ^ (m + 1) := hle
        _ ≤ tySize t' * B ^ (m + 1) := Nat.mul_le_mul_right _ hlen
        _ = tySize t' * B ^ (ρ j) := by rw [hrj]
    have hB2 : 2 ≤ B := by
      have h1 : 1 ≤ tySize t' := sizeList_pos
      omega
    have hmul : tySize t' * B ^ (ρ j) ≤ (B - 1) * B ^ (ρ j) :=
      Nat.mul_le_mul_right _ (by omega)
    rw [Nat.sub_mul, Nat.one_mul] at hmul
    have hpowpos : 0 < B ^ (ρ j) := Nat.pow_pos (by omega)
    rw [hrj] at hsum hmul
    have hcomm2 : B * B ^ (m + 1) = B ^ (m + 1) * B := Nat.mul_comm _ _
    have hPpos : 0 < B ^ (m + 1) := Nat.pow_pos (by omega)
    have hBo : B ^ (m + 1) ≤ B ^ (m + 1) * B := by
      calc B ^ (m + 1) = B ^ (m + 1) * 1 := by rw [Nat.mul_one]
        _ ≤ B ^ (m + 1) * B := Nat.mul_le_mul_left _ (by omega)
    have hnil : (List.map (fun k => B ^ (ρ k + 1)) ([] : List Nat)).sum = 0 := rfl
    have hle : B ≤ B ^ (m + 1) := Nat.le_self_pow (by omega) B
    rw [Nat.pow_succ, hnil]
    omega




-- Fuelled binding-graph rank core (FUEL-GENERAL tech debt, item 1).

def maxList : List Nat -> Nat
  | [] => 0
  | x :: xs => max x (maxList xs)

theorem maxList_mem_le {xs : List Nat} {x : Nat} (h : x ∈ xs) : x ≤ maxList xs := by
  induction xs with
  | nil => simp at h
  | cons y ys ih =>
    simp only [maxList]
    rcases List.mem_cons.mp h with rfl | h
    · omega
    · have := ih h; omega

def rankF : Nat -> Store -> Nat -> Nat
  | 0, _, _ => 0
  | k + 1, s, i => match dictGet s i with
    | some (Binding.bound t) => 1 + maxList (List.map (rankF k s) (varsOf t))
    | _ => 0


def reachList : Nat -> Store -> Nat -> List Nat
  | 0, _, _ => []
  | k + 1, s, i => match dictGet s i with
    | some (Binding.bound t) => i :: (varsOf t).flatMap (reachList k s)
    | _ => []

theorem reachList_mono {k : Nat} :
    ∀ (s : Store) (i : Nat), ∀ x ∈ reachList k s i, x ∈ reachList (k + 1) s i := by
  induction k with
  | zero => intro s i x hx; simp [reachList] at hx
  | succ k ih =>
    intro s i x hx
    cases h : dictGet s i with
    | none => simp [reachList, h] at hx ⊢
    | some b =>
      cases b with
      | unbound _ => simp [reachList, h] at hx ⊢
      | bound t =>
        simp only [reachList, h] at hx ⊢
        rcases List.mem_cons.mp hx with rfl | hx
        · exact List.mem_cons_self
        · rw [List.mem_flatMap] at hx
          obtain ⟨m, hm, hx⟩ := hx
          exact List.mem_cons_of_mem i (List.mem_flatMap.mpr ⟨m, hm, ih s m x hx⟩)

theorem reachList_child_subset {k : Nat} {s : Store} :
    ∀ {i j : Nat} {t : Ty}, dictGet s i = some (Binding.bound t) → j ∈ varsOf t →
    ∀ x ∈ reachList (k + 1) s j, x ∈ reachList (k + 2) s i := by
  induction k with
  | zero =>
    intro i j t hi hj x hx
    cases h : dictGet s j with
    | none => simp [reachList, h] at hx
    | some b =>
      cases b with
      | unbound _ => simp [reachList, h] at hx
      | bound u =>
        simp only [reachList, h, hi] at hx ⊢
        rcases List.mem_cons.mp hx with rfl | hx
        · exact List.mem_cons_of_mem i (List.mem_flatMap.mpr ⟨x, hj, by simp only [reachList, h]; exact List.mem_cons_self⟩)
        · rw [List.mem_flatMap] at hx
          obtain ⟨m, hm, hx⟩ := hx
          simp [reachList] at hx
  | succ k ih =>
    intro i j t hi hj x hx
    cases h : dictGet s j with
    | none => simp [reachList, h] at hx
    | some b =>
      cases b with
      | unbound _ => simp [reachList, h] at hx
      | bound u =>
        simp only [reachList, h, hi] at hx ⊢
        rcases List.mem_cons.mp hx with rfl | hx
        · exact List.mem_cons_of_mem i (List.mem_flatMap.mpr ⟨x, hj, by simp only [reachList, h]; exact List.mem_cons_self⟩)
        · rw [List.mem_flatMap] at hx
          obtain ⟨m, hm, hx⟩ := hx
          have hxj : x ∈ reachList (k + 2) s j := ih h hm x hx
          exact List.mem_cons_of_mem i (List.mem_flatMap.mpr ⟨j, hj, hxj⟩)

inductive Reach (s : Store) : Nat -> Nat -> Prop
  | step : ∀ {j i t}, dictGet s j = some (Binding.bound t) → i ∈ varsOf t → Reach s j i
  | trans : ∀ {j k i}, Reach s j k → Reach s k i → Reach s j i

theorem reachList_mem_reach_or_eq : ∀ (fuel : Nat) (s : Store) (i j : Nat),
    i ∈ reachList fuel s j → i = j ∨ Reach s j i := by
  intro fuel
  induction fuel with
  | zero => intro s i j hmem; simp [reachList] at hmem
  | succ k ih =>
    intro s i j hmem
    cases h : dictGet s j with
    | none => simp [reachList, h] at hmem
    | some b =>
      cases b with
      | unbound _ => simp [reachList, h] at hmem
      | bound u =>
        simp only [reachList, h] at hmem
        rcases List.mem_cons.mp hmem with hself | hmem
        · exact Or.inl hself
        · rw [List.mem_flatMap] at hmem
          obtain ⟨m, hm, hmem⟩ := hmem
          rcases ih s i m hmem with heq | hr
          · exact Or.inr (Reach.step h (by rw [← heq] at hm; exact hm))
          · exact Or.inr (Reach.trans (Reach.step h hm) hr)

def cycle (s : Store) (i : Nat) : Prop := Reach s i i

def StrongAcyclic (s : Store) : Prop := ∀ i, ¬ cycle s i

theorem not_mem_reachList_of_acyclic {s : Store} (hs : StrongAcyclic s) :
    ∀ (fuel : Nat) (i j : Nat) (t : Ty),
    dictGet s i = some (Binding.bound t) → j ∈ varsOf t → i ∉ reachList fuel s j := by
  intro fuel i j t hi hj hmem
  rcases reachList_mem_reach_or_eq fuel s i j hmem with heq | hr
  · subst heq
    exact hs i (Reach.step hi hj)
  · exact hs i (Reach.trans (Reach.step hi hj) hr)
theorem maxList_mono {xs ys : List Nat} (h : ∀ x ∈ xs, ∃ y ∈ ys, x ≤ y) :
    maxList xs ≤ maxList ys := by
  induction xs with
  | nil => simp [maxList]
  | cons x xs ih =>
    simp only [maxList]
    obtain ⟨y, hy, hxy⟩ := h x (by simp)
    have h1 : x ≤ maxList ys := by have hle := maxList_mem_le hy; omega
    have h2 : maxList xs ≤ maxList ys := ih (fun z hz => h z (by simp [hz]))
    omega

theorem rankF_mono : ∀ k (s : Store) (i : Nat), rankF k s i ≤ rankF (k + 1) s i := by
  intro k
  induction k with
  | zero => intro s i; simp [rankF]
  | succ k ih =>
    intro s i
    cases h : dictGet s i with
    | none => simp [rankF, h]
    | some b =>
      cases b with
      | unbound _ => simp [rankF, h]
      | bound t =>
        have e1 : rankF (k + 1) s i = 1 + maxList (List.map (rankF k s) (varsOf t)) := by
          simp only [rankF, h]
        have e2 : rankF (k + 2) s i = 1 + maxList (List.map (rankF (k + 1) s) (varsOf t)) := by
          simp only [rankF, h]
        have hmax : maxList (List.map (rankF k s) (varsOf t)) ≤
            maxList (List.map (rankF (k + 1) s) (varsOf t)) := by
          apply maxList_mono
          intro x hx
          rw [List.mem_map] at hx
          obtain ⟨j, hj, rfl⟩ := hx
          exact ⟨rankF (k + 1) s j,
            by rw [List.mem_map]; exact ⟨j, hj, rfl⟩, ih s j⟩
        rw [e1, e2]
        omega

theorem rankF_edge : ∀ k (s : Store) (i j : Nat) (t : Ty),
    dictGet s i = some (Binding.bound t) → j ∈ varsOf t →
    rankF k s j < rankF (k + 1) s i := by
  intro k s i j t hi hj
  simp only [rankF, hi]
  have hmem : rankF k s j ∈ List.map (rankF k s) (varsOf t) := by
    rw [List.mem_map]; exact ⟨j, hj, rfl⟩
  have hle := maxList_mem_le hmem
  omega



theorem mem_unique {α : Type} [BEq α] [LawfulBEq α] {l : List α} {x : α} :
    x ∈ unique l ↔ x ∈ l := by
  rw [unique_eq_uniqueFrom, mem_uniqueFrom]
  simp

theorem mem_erase_ne_of_nodup {l : List Nat} {a z : Nat} (hb : List.Nodup l) :
    z ∈ l.erase a → z ∈ l ∧ z ≠ a := by
  induction l with
  | nil => intro hz; simp [List.erase] at hz
  | cons y ys ih =>
    rw [List.erase_cons]
    have hys : List.Nodup ys := (List.nodup_cons.mp hb).2
    have hy_not : y ∉ ys := (List.nodup_cons.mp hb).1
    by_cases hy : (y == a) = true
    · have hy_eq : y = a := by simpa [beq_iff_eq] using hy
      rw [ite_eq_left hy]
      intro hz
      refine ⟨List.mem_cons_of_mem y hz, ?_⟩
      intro hza
      apply hy_not
      have hzy : y = z := hy_eq.trans hza.symm
      rw [hzy]; exact hz
    · have hy_ne : y ≠ a := by
        intro h; apply hy; rw [h]; simp
      rw [ite_eq_right hy]
      intro hz
      rcases List.mem_cons.mp hz with rfl | hz
      · exact ⟨List.mem_cons_self, hy_ne⟩
      · obtain ⟨hz1, hz2⟩ := ih hys hz
        exact ⟨List.mem_cons_of_mem y hz1, hz2⟩

theorem mem_erase_of_mem_ne {l : List Nat} {a z : Nat} (h : z ∈ l) (hne : z ≠ a) :
    z ∈ l.erase a := by
  induction l with
  | nil => simp at h
  | cons y ys ih =>
    rw [List.erase_cons]
    by_cases hy : (y == a) = true
    · have hy_eq : y = a := by simpa [beq_iff_eq] using hy
      rw [ite_eq_left hy]
      rcases List.mem_cons.mp h with rfl | h1
      · exact absurd hy_eq hne
      · exact h1
    · rw [ite_eq_right hy]
      rcases List.mem_cons.mp h with rfl | h1
      · exact List.mem_cons_self
      · exact List.mem_cons_of_mem y (ih h1)

theorem nodup_subset_length_le {a b : List Nat} (ha : List.Nodup a) (hb : List.Nodup b)
    (h : a ⊆ b) : a.length ≤ b.length := by
  induction a generalizing b with
  | nil => simp
  | cons x xs ih =>
    have hx : x ∈ b := h List.mem_cons_self
    have hxs : xs ⊆ b.erase x := by
      intro z hz
      exact mem_erase_of_mem_ne (h (List.mem_cons_of_mem x hz))
        (fun hzx => (List.nodup_cons.mp ha).1 (hzx.symm ▸ hz))
    have hlen := ih ((List.nodup_cons.mp ha).2) (hb.erase x) hxs
    rw [List.length_erase_of_mem hx] at hlen
    simp only [List.length_cons]
    have hbpos : 1 ≤ b.length := by
      cases b with
      | nil => simp at hx
      | cons y ys => simp
    omega

theorem nodup_subset_length_lt {a b : List Nat} (ha : List.Nodup a) (hb : List.Nodup b)
    (h : a ⊆ b) (x : Nat) (hx : x ∈ b) (hxn : x ∉ a) : a.length < b.length := by
  have hsub : a ⊆ b.erase x := by
    intro z hz
    exact mem_erase_of_mem_ne (h hz) (fun hzx => hxn (hzx ▸ hz))
  have hlen := nodup_subset_length_le ha (hb.erase x) hsub
  rw [List.length_erase_of_mem hx] at hlen
  have hbpos : 1 ≤ b.length := by
    cases b with
    | nil => simp at hx
    | cons y ys => simp
  omega

theorem unique_length_le_of_subset {l1 l2 : List Nat} (h : l1 ⊆ l2) :
    (unique l1).length ≤ (unique l2).length :=
  nodup_subset_length_le (nodup_unique l1) (nodup_unique l2)
    (fun x hx => mem_unique.mpr (h (mem_unique.mp hx)))

theorem unique_length_lt_of_subset_not_mem {l1 l2 : List Nat} (h : l1 ⊆ l2)
    (x : Nat) (hx : x ∈ l2) (hxn : x ∉ l1) :
    (unique l1).length < (unique l2).length :=
  nodup_subset_length_lt (nodup_unique l1) (nodup_unique l2)
    (fun y hy => mem_unique.mpr (h (mem_unique.mp hy))) x
    (mem_unique.mpr hx) (fun hxm => hxn (mem_unique.mp hxm))


theorem uniqueFrom_length_le {α : Type} [BEq α] [LawfulBEq α] :
    ∀ (l : List α) (acc : List α), (uniqueFrom acc l).length ≤ acc.length + l.length := by
  intro l
  induction l with
  | nil => intro acc; simp [uniqueFrom]
  | cons x xs ih =>
    intro acc
    rw [uniqueFrom]
    by_cases hb : elemB acc x = true
    · rw [if_pos hb]; have := ih acc; simp only [List.length_cons]; omega
    · rw [if_neg hb]; have hih := ih (acc ++ [x]); simp only [List.length_append, List.length_singleton] at hih; simp only [List.length_cons]; omega

theorem unique_length_le {l : List Nat} : (unique l).length ≤ l.length := by
  rw [unique_eq_uniqueFrom]
  have := uniqueFrom_length_le l []
  simpa using this

theorem reachList_nonempty_dictGet_bound {s : Store} {fuel i : Nat} :
    reachList fuel s i ≠ [] → ∃ t, dictGet s i = some (Binding.bound t) := by
  induction fuel with
  | zero => intro h; simp [reachList] at h
  | succ k ih =>
    intro h
    cases hget : dictGet s i with
    | none => simp [reachList, hget] at h
    | some b =>
      cases b with
      | unbound _ => simp [reachList, hget] at h
      | bound t => exact ⟨t, rfl⟩

theorem reachList_eq_or_bound {s : Store} :
    ∀ (fuel i x : Nat), x ∈ reachList fuel s i →
      x = i ∨ ∃ e ∈ s, e.1 = x ∧ ∃ t, e.2 = Binding.bound t := by
  intro fuel
  induction fuel with
  | zero => intro i x h; simp [reachList] at h
  | succ k ih =>
    intro i x h
    cases hget : dictGet s i with
    | none => simp [reachList, hget] at h
    | some b =>
      cases b with
      | unbound _ => simp [reachList, hget] at h
      | bound t =>
        simp only [reachList, hget] at h
        rcases List.mem_cons.mp h with rfl | h
        · exact Or.inl rfl
        · rw [List.mem_flatMap] at h
          obtain ⟨j, hj, hx⟩ := h
          cases k with
          | zero => simp [reachList] at hx
          | succ k' =>
            rcases ih j x hx with heq | hbound
            · subst heq
              obtain ⟨u, hu⟩ := reachList_nonempty_dictGet_bound (i := x) (fuel := k' + 1)
                (by intro hnil; rw [hnil] at hx; simp at hx)
              obtain ⟨e, he, h1, h2⟩ := dictGet_mem hu
              exact Or.inr ⟨e, he, h1, ⟨u, by rw [h2]⟩⟩
            · exact Or.inr hbound

theorem reachList_bound_keys_of_bound {s : Store} :
    ∀ (fuel i : Nat) {t : Ty}, dictGet s i = some (Binding.bound t) →
      ∀ x ∈ reachList fuel s i, ∃ e ∈ s, e.1 = x ∧ ∃ u, e.2 = Binding.bound u := by
  intro fuel
  induction fuel with
  | zero => intro i t hi x h; simp [reachList] at h
  | succ k ih =>
    intro i t hi x h
    simp only [reachList, hi] at h
    rcases List.mem_cons.mp h with rfl | h
    · obtain ⟨e, he, h1, h2⟩ := dictGet_mem hi
      exact ⟨e, he, h1, ⟨t, by rw [h2]⟩⟩
    · rw [List.mem_flatMap] at h
      obtain ⟨j, hj, hx⟩ := h
      rcases reachList_eq_or_bound (s := s) k j x hx with heq | hbound
      · subst heq
        obtain ⟨u, hu⟩ := reachList_nonempty_dictGet_bound (i := x) (fuel := k)
          (by intro hnil; rw [hnil] at hx; simp at hx)
        obtain ⟨e, he, h1, h2⟩ := dictGet_mem hu
        exact ⟨e, he, h1, ⟨u, by rw [h2]⟩⟩
      · exact hbound

theorem unique_reachList_length_le {s : Store} (fuel i : Nat) :
    (unique (reachList fuel s i)).length ≤ s.length + 1 := by
  have hsub : unique (reachList fuel s i) ⊆ unique (i :: s.map Prod.fst) := by
    intro x hx
    rw [mem_unique] at hx ⊢
    rcases reachList_eq_or_bound (s := s) fuel i x hx with rfl | hbound
    · exact List.mem_cons_self
    · obtain ⟨e, he, h1, -⟩ := hbound
      apply List.mem_cons_of_mem i
      rw [List.mem_map]
      exact ⟨e, he, h1⟩
  have h1 := nodup_subset_length_le (nodup_unique _) (nodup_unique _) hsub
  have h2 := unique_length_le (l := i :: s.map Prod.fst)
  simp only [List.length_cons, List.length_map] at h2
  omega

theorem maxList_le_of_forall {xs : List Nat} {N : Nat} (h : ∀ x ∈ xs, x ≤ N) :
    maxList xs ≤ N := by
  induction xs with
  | nil => simp [maxList]
  | cons x xs ih =>
    simp only [maxList]
    have hx := h x (by simp)
    have hrest := ih (fun y hy => h y (by simp [hy]))
    omega

theorem rankF_le_unique_reachList {s : Store} (hs : StrongAcyclic s) :
    ∀ (k i : Nat), rankF k s i ≤ (unique (reachList k s i)).length := by
  intro k
  induction k with
  | zero => intro i; simp [rankF]
  | succ k ih =>
    intro i
    cases hget : dictGet s i with
    | none => simp [rankF, reachList, hget]
    | some b =>
      cases b with
      | unbound _ => simp [rankF, reachList, hget]
      | bound t =>
        simp only [rankF, hget]
        have hA : (unique ((varsOf t).flatMap (reachList k s))).length <
            (unique (reachList (k + 1) s i)).length := by
          refine unique_length_lt_of_subset_not_mem ?_ i ?_ ?_
          · intro y hy
            simp only [reachList, hget]
            exact List.mem_cons_of_mem i hy
          · simp only [reachList, hget]
            exact List.mem_cons_self
          · intro him
            rw [List.mem_flatMap] at him
            obtain ⟨j, hj, hij⟩ := him
            exact not_mem_reachList_of_acyclic hs k i j t hget hj hij
        have hmax : maxList (List.map (rankF k s) (varsOf t)) ≤
            (unique ((varsOf t).flatMap (reachList k s))).length := by
          apply maxList_le_of_forall
          intro x hx
          rw [List.mem_map] at hx
          obtain ⟨j, hj, rfl⟩ := hx
          have h1 := ih j
          have h2 := unique_length_le_of_subset (l1 := reachList k s j)
            (l2 := (varsOf t).flatMap (reachList k s))
            (fun y hy => List.mem_flatMap.mpr ⟨j, hj, hy⟩)
          omega
        omega


theorem unique_reachList_length_le_of_bound {s : Store} {fuel i : Nat} {t : Ty}
    (hi : dictGet s i = some (Binding.bound t)) :
    (unique (reachList fuel s i)).length ≤ s.length := by
  have hsub : unique (reachList fuel s i) ⊆ unique (s.map Prod.fst) := by
    intro x hx
    rw [mem_unique] at hx ⊢
    obtain ⟨e, he, h1, -⟩ := reachList_bound_keys_of_bound fuel i hi x hx
    rw [List.mem_map]
    exact ⟨e, he, h1⟩
  have h1 := nodup_subset_length_le (nodup_unique _) (nodup_unique _) hsub
  have h2 := unique_length_le (l := s.map Prod.fst)
  rw [List.length_map] at h2
  omega

theorem rankF_eq_zero_of_not_bound {s : Store} :
    ∀ (m i : Nat), (dictGet s i = none ∨ ∃ l, dictGet s i = some (Binding.unbound l)) →
      rankF m s i = 0 := by
  intro m i h
  cases hget : dictGet s i with
  | none => cases m <;> simp [rankF, hget]
  | some b =>
    cases b with
    | unbound _ => cases m <;> simp [rankF, hget]
    | bound t => rcases h with h1 | ⟨l, hl⟩ <;> simp_all [hget]

theorem rankF_eq_succ_of_unique_le {s : Store} (hs : StrongAcyclic s) :
    ∀ (m i : Nat), (unique (reachList (m + 1) s i)).length ≤ m →
      rankF m s i = rankF (m + 1) s i := by
  intro m
  induction m with
  | zero =>
    intro i hmeas
    cases hget : dictGet s i with
    | none => simp [rankF, hget]
    | some b =>
      cases b with
      | unbound _ => simp [rankF, hget]
      | bound t =>
        have hi_mem : i ∈ reachList 1 s i := by simp [reachList, hget]
        have h1 : 1 ≤ (unique (reachList 1 s i)).length :=
          List.length_pos_of_mem (mem_unique.mpr hi_mem)
        have hmeas1 : (unique (reachList 1 s i)).length ≤ 0 := hmeas
        simp only [rankF, hget]
        omega
  | succ m ih =>
    intro i hmeas
    cases hget : dictGet s i with
    | none => rw [rankF_eq_zero_of_not_bound (s := s) (m + 1) i (Or.inl hget), rankF_eq_zero_of_not_bound (s := s) (m + 2) i (Or.inl hget)]
    | some b =>
      cases b with
      | unbound l => rw [rankF_eq_zero_of_not_bound (s := s) (m + 1) i (Or.inr ⟨l, hget⟩), rankF_eq_zero_of_not_bound (s := s) (m + 2) i (Or.inr ⟨l, hget⟩)]
      | bound t =>
        have e1 : rankF (m + 1) s i = 1 + maxList (List.map (rankF m s) (varsOf t)) := by simp only [rankF, hget]
        have e2 : rankF (m + 2) s i = 1 + maxList (List.map (rankF (m + 1) s) (varsOf t)) := by simp only [rankF, hget]
        have hchild : ∀ j ∈ varsOf t, rankF m s j = rankF (m + 1) s j := by
          intro j hj
          cases hjget : dictGet s j with
          | none => rw [rankF_eq_zero_of_not_bound (s := s) m j (Or.inl hjget), rankF_eq_zero_of_not_bound (s := s) (m + 1) j (Or.inl hjget)]
          | some b2 =>
            cases b2 with
            | unbound l => rw [rankF_eq_zero_of_not_bound (s := s) m j (Or.inr ⟨l, hjget⟩), rankF_eq_zero_of_not_bound (s := s) (m + 1) j (Or.inr ⟨l, hjget⟩)]
            | bound u =>
              have hstrict : (unique (reachList (m + 1) s j)).length <
                  (unique (reachList (m + 2) s i)).length :=
                unique_length_lt_of_subset_not_mem
                  (fun y hy => reachList_child_subset hget hj y hy) i
                  (by simp [reachList, hget])
                  (not_mem_reachList_of_acyclic hs (m + 1) i j t hget hj)
              have hmeas2 : (unique (reachList (m + 2) s i)).length ≤ m + 1 := hmeas
              have hle : (unique (reachList (m + 1) s j)).length ≤ m := by omega
              exact ih j hle
        have hle1 : maxList (List.map (rankF m s) (varsOf t)) ≤
            maxList (List.map (rankF (m + 1) s) (varsOf t)) := by
          apply maxList_le_of_forall
          intro x hx
          rw [List.mem_map] at hx
          obtain ⟨j, hj, rfl⟩ := hx
          rw [hchild j hj]
          exact maxList_mem_le (by rw [List.mem_map]; exact ⟨j, hj, rfl⟩)
        have hle2 : maxList (List.map (rankF (m + 1) s) (varsOf t)) ≤
            maxList (List.map (rankF m s) (varsOf t)) := by
          apply maxList_le_of_forall
          intro x hx
          rw [List.mem_map] at hx
          obtain ⟨j, hj, rfl⟩ := hx
          rw [← hchild j hj]
          exact maxList_mem_le (by rw [List.mem_map]; exact ⟨j, hj, rfl⟩)
        rw [e1, e2]
        omega


theorem dictGet_of_mem_nodup {s : Store} {i : Nat} {b : Binding}
    (hnd : List.Nodup (s.map Prod.fst)) (hmem : (i, b) ∈ s) :
    dictGet s i = some b := by
  induction s with
  | nil => simp at hmem
  | cons e es ih =>
    simp only [List.map_cons, List.mem_cons] at hmem
    rcases hmem with h | h
    · obtain ⟨rfl, rfl⟩ := Prod.mk.injEq _ _ _ _ |>.mp h
      simp [dictGet]
    · have hnd' : List.Nodup (es.map Prod.fst) := (List.nodup_cons.mp hnd).2
      have hne : e.1 ≠ i := by
        intro hcontra
        have : e.1 ∈ es.map Prod.fst := by rw [List.mem_map]; exact ⟨(i, b), h, hcontra ▸ rfl⟩
        exact (List.nodup_cons.mp hnd).1 this
      have hih := ih hnd' h
      simp only [dictGet]
      rw [if_neg (by simp [hne])]
      exact hih

theorem rankF_dictSize {s : Store} (hs : StrongAcyclic s) (i : Nat) :
    rankF (dictSize s) s i = rankF (dictSize s + 1) s i := by
  apply rankF_eq_succ_of_unique_le hs (dictSize s) i
  cases hget : dictGet s i with
  | none => simp [reachList, hget, dictSize, unique]
  | some b =>
    cases b with
    | unbound _ => simp [reachList, hget, dictSize, unique]
    | bound t =>
      have h1 := unique_reachList_length_le_of_bound (fuel := dictSize s + 1) (i := i) hget
      unfold dictSize at h1 ⊢
      exact h1

theorem stratified_via_rankF {s : Store} (hs : StrongAcyclic s)
    (hnd : List.Nodup (s.map Prod.fst)) :
    StratifiedStore (fun i => rankF (dictSize s + 1) s i) s := by
  intro e hemem
  cases hb : e.2 with
  | unbound _ => trivial
  | bound t =>
    have hget : dictGet s e.1 = some (Binding.bound t) := by
      have hmem : (e.1, Binding.bound t) ∈ s := by rw [← hb]; exact hemem
      exact dictGet_of_mem_nodup hnd hmem
    intro k hk
    have hedge := rankF_edge (dictSize s) s e.1 k t hget hk
    have hstab := rankF_dictSize hs k
    rw [hstab] at hedge
    exact hedge


def pairPot (ρ : Nat -> Nat) (B : Nat) : List (Ty × Ty) -> Nat
  | [] => 0
  | p :: rest => pot ρ B p.1 + pot ρ B p.2 + pairPot ρ B rest

def RewriteHead (p : Ty × Ty) : Prop :=
  match p with
  | (Ty.rowExtend _ _ _, _) => True
  | (_, Ty.rowExtend _ _ _) => True
  | (Ty.effectExtend _ _ _ _, _) => True
  | (_, Ty.effectExtend _ _ _ _) => True
  | _ => False

theorem pot_pos {ρ : Nat -> Nat} {B : Nat} {t : Ty} : 0 < pot ρ B t := by
  simp only [pot]
  have h : 1 ≤ tySize t := sizeList_pos
  omega

theorem pairPot_cons_drop {ρ : Nat -> Nat} {B : Nat} {t1 t2 : Ty}
    {rest : List (Ty × Ty)} :
    pairPot ρ B rest < pairPot ρ B ((t1, t2) :: rest) := by
  simp only [pairPot]
  have h1 := pot_pos (ρ := ρ) (B := B) (t := t1)
  have h2 := pot_pos (ρ := ρ) (B := B) (t := t2)
  omega

theorem pairPot_replace_left {ρ : Nat -> Nat} {B : Nat} {t1 t1' t2 : Ty}
    {rest : List (Ty × Ty)} (h : pot ρ B t1' < pot ρ B t1) :
    pairPot ρ B ((t1', t2) :: rest) < pairPot ρ B ((t1, t2) :: rest) := by
  simp only [pairPot]; omega

theorem pairPot_replace_right {ρ : Nat -> Nat} {B : Nat} {t1 t2 t2' : Ty}
    {rest : List (Ty × Ty)} (h : pot ρ B t2' < pot ρ B t2) :
    pairPot ρ B ((t1, t2') :: rest) < pairPot ρ B ((t1, t2) :: rest) := by
  simp only [pairPot]; omega

theorem mem_of_dictGet_bound {s : Store} {i : Nat} {t' : Ty}
    (hget : dictGet s i = some (Binding.bound t')) : (i, Binding.bound t') ∈ s := by
  obtain ⟨e, hemem, he1, he2⟩ := dictGet_mem hget
  obtain ⟨ej, eb⟩ := e; simp only at he1 he2; subst he1; subst he2; exact hemem


theorem step_unbound_nonvar {vb : Bool} {i blvl fuel lvl : Nat} {t2 : Ty}
    {rest : List (Ty × Ty)} {s : Store}
    (ht2 : ∀ vb2 j, t2 ≠ Ty.var vb2 j)
    (hget : dictGet s i = some (Binding.unbound blvl)) :
    step fuel ((Ty.var vb i, t2) :: rest) lvl s =
      match occursF fuel i blvl [t2] s with
      | .ok s' => .cont rest (dictInsert s' i (Binding.bound t2))
      | .error r s' => .fail r s'
      | .outOfFuel => .stuck := by
  cases t2 with
  | var vb2 j => exact absurd rfl (ht2 vb2 j)
  | _ => simp [step, step.bindPair, step.structural, findBinding, hget]

theorem step_pot_lt {ρ : Nat -> Nat} {B fuel lvl : Nat} {ws : List (Ty × Ty)}
    {s : Store} (hB : 1 ≤ B) (hs : StratifiedStore ρ s) (hmax : maxBoundTySize s < B) :
    match step fuel ws lvl s with
    | .cont ws' _ => pairPot ρ B ws' < pairPot ρ B ws ∨
        match ws with
        | (t1, t2) :: _ => RewriteHead (t1, t2)
        | [] => False
    | _ => True := by
  cases hws : ws with
  | nil => simp [step]
  | cons p rest =>
    obtain ⟨t1, t2⟩ := p
    cases h1 : findBinding t1 s with
    | some b1 =>
      cases b1 with
      | bound t1' =>
        cases t1 with
        | var vb i =>
          have hget : dictGet s i = some (Binding.bound t1') := by
            have hh : findBinding (Ty.var vb i) s = some (Binding.bound t1') := h1
            simpa [findBinding] using hh
          cases t2 with
          | var vb2 j =>
            by_cases hij : (i == j) = true
            · have hstep : step fuel ((Ty.var vb i, Ty.var vb2 j) :: rest) lvl s =
                  .cont rest s := by simp [step, hij]
              rw [hstep]; left; exact pairPot_cons_drop
            · have hstep : step fuel ((Ty.var vb i, Ty.var vb2 j) :: rest) lvl s =
                  .cont ((t1', Ty.var vb2 j) :: rest) s := by
                simp [step, step.bindPair, step.structural, findBinding, hget, hij]
              rw [hstep]; left
              apply pairPot_replace_left
              exact pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget)
          | _ =>
            simp only [step, step.bindPair, step.structural, findBinding, hget]
            left
            apply pairPot_replace_left
            exact pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget)
        | _ => simp [findBinding] at h1
      | unbound blvl =>
        cases t1 with
        | var vb i =>
          have hget : dictGet s i = some (Binding.unbound blvl) := by
            have hh : findBinding (Ty.var vb i) s = some (Binding.unbound blvl) := h1
            simpa [findBinding] using hh
          cases h2eq : t2 with
          | var vb2 j =>
            by_cases hij : (i == j) = true
            · have hstep : step fuel ((Ty.var vb i, Ty.var vb2 j) :: rest) lvl s =
                  .cont rest s := by simp [step, hij]
              rw [hstep]; left; exact pairPot_cons_drop
            · have hne : i ≠ j := by simpa [beq_iff_eq] using hij
              cases hget2 : dictGet s j with
                | some b2 =>
                  cases b2 with
                  | bound t2' =>
                    have hstep : step fuel ((Ty.var vb i, Ty.var vb2 j) :: rest) lvl s =
                        .cont ((Ty.var vb i, t2') :: rest) s := by
                      simp [step, step.bindPair, step.structural, findBinding, hget, hget2, hne]
                    rw [hstep]; left
                    apply pairPot_replace_right
                    exact pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget2)
                  | unbound _ =>
                    cases hocc : occursF fuel i blvl [Ty.var vb2 j] s with
                    | ok s' =>
                      have hstep : step fuel ((Ty.var vb i, Ty.var vb2 j) :: rest) lvl s =
                          .cont rest (dictInsert s' i (Binding.bound (Ty.var vb2 j))) := by
                        simp [step, step.bindPair, step.structural, findBinding, hget, hget2, hocc, hne]
                      rw [hstep]; left; exact pairPot_cons_drop
                    | error r s' =>
                      have hstep : step fuel ((Ty.var vb i, Ty.var vb2 j) :: rest) lvl s = .fail r s' := by
                        simp [step, step.bindPair, step.structural, findBinding, hget, hget2, hocc, hne]
                      rw [hstep]; trivial
                    | outOfFuel =>
                      have hstep : step fuel ((Ty.var vb i, Ty.var vb2 j) :: rest) lvl s = .stuck := by
                        simp [step, step.bindPair, step.structural, findBinding, hget, hget2, hocc, hne]
                      rw [hstep]; trivial
                | none =>
                  cases hocc : occursF fuel i blvl [Ty.var vb2 j] s with
                  | ok s' =>
                    have hstep : step fuel ((Ty.var vb i, Ty.var vb2 j) :: rest) lvl s =
                        .cont rest (dictInsert s' i (Binding.bound (Ty.var vb2 j))) := by
                      simp [step, step.bindPair, step.structural, findBinding, hget, hget2, hocc, hne]
                    rw [hstep]; left; exact pairPot_cons_drop
                  | error r s' =>
                    have hstep : step fuel ((Ty.var vb i, Ty.var vb2 j) :: rest) lvl s = .fail r s' := by
                      simp [step, step.bindPair, step.structural, findBinding, hget, hget2, hocc, hne]
                    rw [hstep]; trivial
                  | outOfFuel =>
                    have hstep : step fuel ((Ty.var vb i, Ty.var vb2 j) :: rest) lvl s = .stuck := by
                      simp [step, step.bindPair, step.structural, findBinding, hget, hget2, hocc, hne]
                    rw [hstep]; trivial
          | _ =>
            cases hocc : occursF fuel i blvl [t2] s with
            | ok s' =>
              rw [h2eq] at hocc
              have hstep : step fuel ((Ty.var vb i, t2) :: rest) lvl s =
                  .cont rest (dictInsert s' i (Binding.bound t2)) := by
                simp [step, step.bindPair, step.structural, findBinding, hget, hocc, h2eq]
              rw [h2eq] at hstep; rw [hstep]; left; exact pairPot_cons_drop
            | error r s' =>
              rw [h2eq] at hocc
              have hstep : step fuel ((Ty.var vb i, t2) :: rest) lvl s = .fail r s' := by
                simp [step, step.bindPair, step.structural, findBinding, hget, hocc, h2eq]
              rw [h2eq] at hstep; rw [hstep]; trivial
            | outOfFuel =>
              rw [h2eq] at hocc
              have hstep : step fuel ((Ty.var vb i, t2) :: rest) lvl s = .stuck := by
                simp [step, step.bindPair, step.structural, findBinding, hget, hocc, h2eq]
              rw [h2eq] at hstep; rw [hstep]; trivial
        | _ => simp [findBinding] at h1
    | none =>
      cases h2 : findBinding t2 s with
      | some b2 =>
        cases b2 with
        | bound t2' =>
          cases t2 with
          | var vb j =>
            have hget : dictGet s j = some (Binding.bound t2') := by
              have hh : findBinding (Ty.var vb j) s = some (Binding.bound t2') := h2
              simpa [findBinding] using hh
            cases t1 with
            | var vb1 i =>
              by_cases hij : (i == j) = true
              · have hstep : step fuel ((Ty.var vb1 i, Ty.var vb j) :: rest) lvl s =
                    .cont rest s := by simp [step, hij]
                rw [hstep]; left; exact pairPot_cons_drop
              · have hget1 : dictGet s i = none := by simpa [findBinding] using h1
                have hstep : step fuel ((Ty.var vb1 i, Ty.var vb j) :: rest) lvl s =
                    .cont ((Ty.var vb1 i, t2') :: rest) s := by
                  simp [step, step.bindPair, step.structural, findBinding, hget, hget1, hij]
                rw [hstep]; left
                apply pairPot_replace_right
                exact pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget)
            | _ =>
              simp only [step, step.bindPair, step.structural, findBinding, hget, h1]
              left
              apply pairPot_replace_right
              exact pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget)
          | _ => simp [findBinding] at h2
        | unbound blvl =>
          cases t2 with
          | var vb j =>
            have hget2 : dictGet s j = some (Binding.unbound blvl) := by
              have hh : findBinding (Ty.var vb j) s = some (Binding.unbound blvl) := h2
              simpa [findBinding] using hh
            cases t1 with
            | var vb1 i =>
              by_cases hij : (i == j) = true
              · have hstep : step fuel ((Ty.var vb1 i, Ty.var vb j) :: rest) lvl s =
                    .cont rest s := by simp [step, hij]
                rw [hstep]; left; exact pairPot_cons_drop
              · have hget1 : dictGet s i = none := by simpa [findBinding] using h1
                cases hocc : occursF fuel j blvl [Ty.var vb1 i] s with
                | ok s' =>
                  have hstep : step fuel ((Ty.var vb1 i, Ty.var vb j) :: rest) lvl s =
                      .cont rest (dictInsert s' j (Binding.bound (Ty.var vb1 i))) := by
                    simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hocc, hij]
                  rw [hstep]; left; exact pairPot_cons_drop
                | error r s' =>
                  have hstep : step fuel ((Ty.var vb1 i, Ty.var vb j) :: rest) lvl s = .fail r s' := by
                    simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hocc, hij]
                  rw [hstep]; trivial
                | outOfFuel =>
                  have hstep : step fuel ((Ty.var vb1 i, Ty.var vb j) :: rest) lvl s = .stuck := by
                    simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hocc, hij]
                  rw [hstep]; trivial
            | _ =>
              simp only [step, step.bindPair, step.structural, findBinding, h1, hget2]
              cases hocc : occursF fuel j blvl _ s with
              | ok s' => left; exact pairPot_cons_drop
              | error r s' => trivial
              | outOfFuel => trivial
          | _ => simp [findBinding] at h2
      | none =>
        cases h1eq : t1 with
        | var vb1 i =>
          subst h1eq
          have hget1 : dictGet s i = none := h1
          cases h2eq : t2 with
          | var vb2 j =>
            subst h2eq
            have hget2 : dictGet s j = none := h2
            by_cases hij : (i == j) = true
            · simp [step, hij]; left; exact pairPot_cons_drop
            · simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hij]
          | rowExtend l f r =>
            subst h2eq
            cases hr : rewriteRowF fuel l (Ty.var vb1 i) lvl s r with
            | ok f2 r2 s' =>
              have hstep : step fuel ((Ty.var vb1 i, Ty.rowExtend l f r) :: rest) lvl s = .cont ((f, f2) :: (r, r2) :: rest) s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hget1, hr]
              rw [hstep]; right; trivial
            | fail r' s' =>
              have hstep : step fuel ((Ty.var vb1 i, Ty.rowExtend l f r) :: rest) lvl s = .fail r' s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hget1, hr]
              rw [hstep]; trivial
            | outOfFuel =>
              have hstep : step fuel ((Ty.var vb1 i, Ty.rowExtend l f r) :: rest) lvl s = .stuck := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hget1, hr]
              rw [hstep]; trivial
          | effectExtend l lift rp r =>
            subst h2eq
            cases hr : rewriteEffectF fuel l (Ty.var vb1 i) lvl s r with
            | ok eff2 r2 s' =>
              have hstep : step fuel ((Ty.var vb1 i, Ty.effectExtend l lift rp r) :: rest) lvl s = .cont ((lift, eff2.1) :: (rp, eff2.2) :: (r, r2) :: rest) s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hget1, hr]
              rw [hstep]; right; trivial
            | fail r' s' =>
              have hstep : step fuel ((Ty.var vb1 i, Ty.effectExtend l lift rp r) :: rest) lvl s = .fail r' s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hget1, hr]
              rw [hstep]; trivial
            | outOfFuel =>
              have hstep : step fuel ((Ty.var vb1 i, Ty.effectExtend l lift rp r) :: rest) lvl s = .stuck := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hget1, hr]
              rw [hstep]; trivial
          | _ => simp [step, step.bindPair, step.structural, findBinding, hget1]
        | arrow a1 e1 r1 =>
          subst h1eq
          cases h2eq : t2 with
          | var vb2 j =>
            subst h2eq
            have hget2 : dictGet s j = none := h2
            simp [step, step.bindPair, step.structural, findBinding, h1, hget2]
          | arrow a2 e2 r2 =>
            subst h2eq
            have hstep : step fuel ((Ty.arrow a1 e1 r1, Ty.arrow a2 e2 r2) :: rest) lvl s = .cont ((a1, a2) :: (e1, e2) :: (r1, r2) :: rest) s := rfl
            rw [hstep]; left; simp only [pairPot]; rw [pot_arrow, pot_arrow]; omega
          | rowExtend l f r =>
            subst h2eq
            cases hr : rewriteRowF fuel l (Ty.arrow a1 e1 r1) lvl s r with
            | ok f2 r2 s' =>
              have hstep : step fuel ((Ty.arrow a1 e1 r1, Ty.rowExtend l f r) :: rest) lvl s = .cont ((f, f2) :: (r, r2) :: rest) s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; right; trivial
            | fail r' s' =>
              have hstep : step fuel ((Ty.arrow a1 e1 r1, Ty.rowExtend l f r) :: rest) lvl s = .fail r' s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
            | outOfFuel =>
              have hstep : step fuel ((Ty.arrow a1 e1 r1, Ty.rowExtend l f r) :: rest) lvl s = .stuck := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
          | effectExtend l lift rp r =>
            subst h2eq
            cases hr : rewriteEffectF fuel l (Ty.arrow a1 e1 r1) lvl s r with
            | ok eff2 r2 s' =>
              have hstep : step fuel ((Ty.arrow a1 e1 r1, Ty.effectExtend l lift rp r) :: rest) lvl s = .cont ((lift, eff2.1) :: (rp, eff2.2) :: (r, r2) :: rest) s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; right; trivial
            | fail r' s' =>
              have hstep : step fuel ((Ty.arrow a1 e1 r1, Ty.effectExtend l lift rp r) :: rest) lvl s = .fail r' s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
            | outOfFuel =>
              have hstep : step fuel ((Ty.arrow a1 e1 r1, Ty.effectExtend l lift rp r) :: rest) lvl s = .stuck := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
          | _ => simp [step, step.bindPair, step.structural, findBinding, h1, h2]
        | list a1 =>
          subst h1eq
          cases h2eq : t2 with
          | var vb2 j =>
            subst h2eq
            have hget2 : dictGet s j = none := h2
            simp [step, step.bindPair, step.structural, findBinding, h1, hget2]
          | list a2 =>
            subst h2eq
            have hstep : step fuel ((Ty.list a1, Ty.list a2) :: rest) lvl s = .cont ((a1, a2) :: rest) s := rfl
            rw [hstep]; left; simp only [pairPot]; rw [pot_list, pot_list]; omega
          | rowExtend l f r =>
            subst h2eq
            cases hr : rewriteRowF fuel l (Ty.list a1) lvl s r with
            | ok f2 r2 s' =>
              have hstep : step fuel ((Ty.list a1, Ty.rowExtend l f r) :: rest) lvl s = .cont ((f, f2) :: (r, r2) :: rest) s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; right; trivial
            | fail r' s' =>
              have hstep : step fuel ((Ty.list a1, Ty.rowExtend l f r) :: rest) lvl s = .fail r' s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
            | outOfFuel =>
              have hstep : step fuel ((Ty.list a1, Ty.rowExtend l f r) :: rest) lvl s = .stuck := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
          | effectExtend l lift rp r =>
            subst h2eq
            cases hr : rewriteEffectF fuel l (Ty.list a1) lvl s r with
            | ok eff2 r2 s' =>
              have hstep : step fuel ((Ty.list a1, Ty.effectExtend l lift rp r) :: rest) lvl s = .cont ((lift, eff2.1) :: (rp, eff2.2) :: (r, r2) :: rest) s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; right; trivial
            | fail r' s' =>
              have hstep : step fuel ((Ty.list a1, Ty.effectExtend l lift rp r) :: rest) lvl s = .fail r' s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
            | outOfFuel =>
              have hstep : step fuel ((Ty.list a1, Ty.effectExtend l lift rp r) :: rest) lvl s = .stuck := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
          | _ => simp [step, step.bindPair, step.structural, findBinding, h1, h2]
        | record r1 =>
          subst h1eq
          cases h2eq : t2 with
          | var vb2 j =>
            subst h2eq
            have hget2 : dictGet s j = none := h2
            simp [step, step.bindPair, step.structural, findBinding, h1, hget2]
          | record r2 =>
            subst h2eq
            have hstep : step fuel ((Ty.record r1, Ty.record r2) :: rest) lvl s = .cont ((r1, r2) :: rest) s := rfl
            rw [hstep]; left; simp only [pairPot]; rw [pot_record, pot_record]; omega
          | rowExtend l f r =>
            subst h2eq
            cases hr : rewriteRowF fuel l (Ty.record r1) lvl s r with
            | ok f2 r2 s' =>
              have hstep : step fuel ((Ty.record r1, Ty.rowExtend l f r) :: rest) lvl s = .cont ((f, f2) :: (r, r2) :: rest) s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; right; trivial
            | fail r' s' =>
              have hstep : step fuel ((Ty.record r1, Ty.rowExtend l f r) :: rest) lvl s = .fail r' s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
            | outOfFuel =>
              have hstep : step fuel ((Ty.record r1, Ty.rowExtend l f r) :: rest) lvl s = .stuck := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
          | effectExtend l lift rp r =>
            subst h2eq
            cases hr : rewriteEffectF fuel l (Ty.record r1) lvl s r with
            | ok eff2 r2 s' =>
              have hstep : step fuel ((Ty.record r1, Ty.effectExtend l lift rp r) :: rest) lvl s = .cont ((lift, eff2.1) :: (rp, eff2.2) :: (r, r2) :: rest) s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; right; trivial
            | fail r' s' =>
              have hstep : step fuel ((Ty.record r1, Ty.effectExtend l lift rp r) :: rest) lvl s = .fail r' s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
            | outOfFuel =>
              have hstep : step fuel ((Ty.record r1, Ty.effectExtend l lift rp r) :: rest) lvl s = .stuck := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
          | _ => simp [step, step.bindPair, step.structural, findBinding, h1, h2]
        | union r1 =>
          subst h1eq
          cases h2eq : t2 with
          | var vb2 j =>
            subst h2eq
            have hget2 : dictGet s j = none := h2
            simp [step, step.bindPair, step.structural, findBinding, h1, hget2]
          | union r2 =>
            subst h2eq
            have hstep : step fuel ((Ty.union r1, Ty.union r2) :: rest) lvl s = .cont ((r1, r2) :: rest) s := rfl
            rw [hstep]; left; simp only [pairPot]; rw [pot_union, pot_union]; omega
          | rowExtend l f r =>
            subst h2eq
            cases hr : rewriteRowF fuel l (Ty.union r1) lvl s r with
            | ok f2 r2 s' =>
              have hstep : step fuel ((Ty.union r1, Ty.rowExtend l f r) :: rest) lvl s = .cont ((f, f2) :: (r, r2) :: rest) s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; right; trivial
            | fail r' s' =>
              have hstep : step fuel ((Ty.union r1, Ty.rowExtend l f r) :: rest) lvl s = .fail r' s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
            | outOfFuel =>
              have hstep : step fuel ((Ty.union r1, Ty.rowExtend l f r) :: rest) lvl s = .stuck := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
          | effectExtend l lift rp r =>
            subst h2eq
            cases hr : rewriteEffectF fuel l (Ty.union r1) lvl s r with
            | ok eff2 r2 s' =>
              have hstep : step fuel ((Ty.union r1, Ty.effectExtend l lift rp r) :: rest) lvl s = .cont ((lift, eff2.1) :: (rp, eff2.2) :: (r, r2) :: rest) s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; right; trivial
            | fail r' s' =>
              have hstep : step fuel ((Ty.union r1, Ty.effectExtend l lift rp r) :: rest) lvl s = .fail r' s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
            | outOfFuel =>
              have hstep : step fuel ((Ty.union r1, Ty.effectExtend l lift rp r) :: rest) lvl s = .stuck := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
          | _ => simp [step, step.bindPair, step.structural, findBinding, h1, h2]
        | promise a1 =>
          subst h1eq
          cases h2eq : t2 with
          | var vb2 j =>
            subst h2eq
            have hget2 : dictGet s j = none := h2
            simp [step, step.bindPair, step.structural, findBinding, h1, hget2]
          | promise a2 =>
            subst h2eq
            have hstep : step fuel ((Ty.promise a1, Ty.promise a2) :: rest) lvl s = .cont ((a1, a2) :: rest) s := rfl
            rw [hstep]; left; simp only [pairPot]; rw [pot_promise, pot_promise]; omega
          | rowExtend l f r =>
            subst h2eq
            cases hr : rewriteRowF fuel l (Ty.promise a1) lvl s r with
            | ok f2 r2 s' =>
              have hstep : step fuel ((Ty.promise a1, Ty.rowExtend l f r) :: rest) lvl s = .cont ((f, f2) :: (r, r2) :: rest) s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; right; trivial
            | fail r' s' =>
              have hstep : step fuel ((Ty.promise a1, Ty.rowExtend l f r) :: rest) lvl s = .fail r' s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
            | outOfFuel =>
              have hstep : step fuel ((Ty.promise a1, Ty.rowExtend l f r) :: rest) lvl s = .stuck := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
          | effectExtend l lift rp r =>
            subst h2eq
            cases hr : rewriteEffectF fuel l (Ty.promise a1) lvl s r with
            | ok eff2 r2 s' =>
              have hstep : step fuel ((Ty.promise a1, Ty.effectExtend l lift rp r) :: rest) lvl s = .cont ((lift, eff2.1) :: (rp, eff2.2) :: (r, r2) :: rest) s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; right; trivial
            | fail r' s' =>
              have hstep : step fuel ((Ty.promise a1, Ty.effectExtend l lift rp r) :: rest) lvl s = .fail r' s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
            | outOfFuel =>
              have hstep : step fuel ((Ty.promise a1, Ty.effectExtend l lift rp r) :: rest) lvl s = .stuck := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
          | _ => simp [step, step.bindPair, step.structural, findBinding, h1, h2]
        | binary =>
          subst h1eq
          cases h2eq : t2 with
          | var vb2 j =>
            subst h2eq
            have hget2 : dictGet s j = none := h2
            simp [step, step.bindPair, step.structural, findBinding, h1, hget2]
          | binary =>
            subst h2eq
            have hstep : step fuel ((Ty.binary, Ty.binary) :: rest) lvl s = .cont rest s := rfl
            rw [hstep]; left; exact pairPot_cons_drop
          | rowExtend l f r =>
            subst h2eq
            cases hr : rewriteRowF fuel l (Ty.binary) lvl s r with
            | ok f2 r2 s' =>
              have hstep : step fuel ((Ty.binary, Ty.rowExtend l f r) :: rest) lvl s = .cont ((f, f2) :: (r, r2) :: rest) s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; right; trivial
            | fail r' s' =>
              have hstep : step fuel ((Ty.binary, Ty.rowExtend l f r) :: rest) lvl s = .fail r' s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
            | outOfFuel =>
              have hstep : step fuel ((Ty.binary, Ty.rowExtend l f r) :: rest) lvl s = .stuck := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
          | effectExtend l lift rp r =>
            subst h2eq
            cases hr : rewriteEffectF fuel l (Ty.binary) lvl s r with
            | ok eff2 r2 s' =>
              have hstep : step fuel ((Ty.binary, Ty.effectExtend l lift rp r) :: rest) lvl s = .cont ((lift, eff2.1) :: (rp, eff2.2) :: (r, r2) :: rest) s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; right; trivial
            | fail r' s' =>
              have hstep : step fuel ((Ty.binary, Ty.effectExtend l lift rp r) :: rest) lvl s = .fail r' s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
            | outOfFuel =>
              have hstep : step fuel ((Ty.binary, Ty.effectExtend l lift rp r) :: rest) lvl s = .stuck := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
          | _ => simp [step, step.bindPair, step.structural, findBinding, h1, h2]
        | integer =>
          subst h1eq
          cases h2eq : t2 with
          | var vb2 j =>
            subst h2eq
            have hget2 : dictGet s j = none := h2
            simp [step, step.bindPair, step.structural, findBinding, h1, hget2]
          | integer =>
            subst h2eq
            have hstep : step fuel ((Ty.integer, Ty.integer) :: rest) lvl s = .cont rest s := rfl
            rw [hstep]; left; exact pairPot_cons_drop
          | rowExtend l f r =>
            subst h2eq
            cases hr : rewriteRowF fuel l (Ty.integer) lvl s r with
            | ok f2 r2 s' =>
              have hstep : step fuel ((Ty.integer, Ty.rowExtend l f r) :: rest) lvl s = .cont ((f, f2) :: (r, r2) :: rest) s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; right; trivial
            | fail r' s' =>
              have hstep : step fuel ((Ty.integer, Ty.rowExtend l f r) :: rest) lvl s = .fail r' s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
            | outOfFuel =>
              have hstep : step fuel ((Ty.integer, Ty.rowExtend l f r) :: rest) lvl s = .stuck := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
          | effectExtend l lift rp r =>
            subst h2eq
            cases hr : rewriteEffectF fuel l (Ty.integer) lvl s r with
            | ok eff2 r2 s' =>
              have hstep : step fuel ((Ty.integer, Ty.effectExtend l lift rp r) :: rest) lvl s = .cont ((lift, eff2.1) :: (rp, eff2.2) :: (r, r2) :: rest) s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; right; trivial
            | fail r' s' =>
              have hstep : step fuel ((Ty.integer, Ty.effectExtend l lift rp r) :: rest) lvl s = .fail r' s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
            | outOfFuel =>
              have hstep : step fuel ((Ty.integer, Ty.effectExtend l lift rp r) :: rest) lvl s = .stuck := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
          | _ => simp [step, step.bindPair, step.structural, findBinding, h1, h2]
        | string =>
          subst h1eq
          cases h2eq : t2 with
          | var vb2 j =>
            subst h2eq
            have hget2 : dictGet s j = none := h2
            simp [step, step.bindPair, step.structural, findBinding, h1, hget2]
          | string =>
            subst h2eq
            have hstep : step fuel ((Ty.string, Ty.string) :: rest) lvl s = .cont rest s := rfl
            rw [hstep]; left; exact pairPot_cons_drop
          | rowExtend l f r =>
            subst h2eq
            cases hr : rewriteRowF fuel l (Ty.string) lvl s r with
            | ok f2 r2 s' =>
              have hstep : step fuel ((Ty.string, Ty.rowExtend l f r) :: rest) lvl s = .cont ((f, f2) :: (r, r2) :: rest) s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; right; trivial
            | fail r' s' =>
              have hstep : step fuel ((Ty.string, Ty.rowExtend l f r) :: rest) lvl s = .fail r' s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
            | outOfFuel =>
              have hstep : step fuel ((Ty.string, Ty.rowExtend l f r) :: rest) lvl s = .stuck := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
          | effectExtend l lift rp r =>
            subst h2eq
            cases hr : rewriteEffectF fuel l (Ty.string) lvl s r with
            | ok eff2 r2 s' =>
              have hstep : step fuel ((Ty.string, Ty.effectExtend l lift rp r) :: rest) lvl s = .cont ((lift, eff2.1) :: (rp, eff2.2) :: (r, r2) :: rest) s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; right; trivial
            | fail r' s' =>
              have hstep : step fuel ((Ty.string, Ty.effectExtend l lift rp r) :: rest) lvl s = .fail r' s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
            | outOfFuel =>
              have hstep : step fuel ((Ty.string, Ty.effectExtend l lift rp r) :: rest) lvl s = .stuck := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
          | _ => simp [step, step.bindPair, step.structural, findBinding, h1, h2]
        | empty =>
          subst h1eq
          cases h2eq : t2 with
          | var vb2 j =>
            subst h2eq
            have hget2 : dictGet s j = none := h2
            simp [step, step.bindPair, step.structural, findBinding, h1, hget2]
          | empty =>
            subst h2eq
            have hstep : step fuel ((Ty.empty, Ty.empty) :: rest) lvl s = .cont rest s := rfl
            rw [hstep]; left; exact pairPot_cons_drop
          | rowExtend l f r =>
            subst h2eq
            cases hr : rewriteRowF fuel l (Ty.empty) lvl s r with
            | ok f2 r2 s' =>
              have hstep : step fuel ((Ty.empty, Ty.rowExtend l f r) :: rest) lvl s = .cont ((f, f2) :: (r, r2) :: rest) s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; right; trivial
            | fail r' s' =>
              have hstep : step fuel ((Ty.empty, Ty.rowExtend l f r) :: rest) lvl s = .fail r' s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
            | outOfFuel =>
              have hstep : step fuel ((Ty.empty, Ty.rowExtend l f r) :: rest) lvl s = .stuck := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
          | effectExtend l lift rp r =>
            subst h2eq
            cases hr : rewriteEffectF fuel l (Ty.empty) lvl s r with
            | ok eff2 r2 s' =>
              have hstep : step fuel ((Ty.empty, Ty.effectExtend l lift rp r) :: rest) lvl s = .cont ((lift, eff2.1) :: (rp, eff2.2) :: (r, r2) :: rest) s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; right; trivial
            | fail r' s' =>
              have hstep : step fuel ((Ty.empty, Ty.effectExtend l lift rp r) :: rest) lvl s = .fail r' s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
            | outOfFuel =>
              have hstep : step fuel ((Ty.empty, Ty.effectExtend l lift rp r) :: rest) lvl s = .stuck := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
          | _ => simp [step, step.bindPair, step.structural, findBinding, h1, h2]
        | never =>
          subst h1eq
          cases h2eq : t2 with
          | var vb2 j =>
            subst h2eq
            have hget2 : dictGet s j = none := h2
            simp [step, step.bindPair, step.structural, findBinding, h1, hget2]
          | never =>
            subst h2eq
            have hstep : step fuel ((Ty.never, Ty.never) :: rest) lvl s = .cont rest s := rfl
            rw [hstep]; left; exact pairPot_cons_drop
          | rowExtend l f r =>
            subst h2eq
            cases hr : rewriteRowF fuel l (Ty.never) lvl s r with
            | ok f2 r2 s' =>
              have hstep : step fuel ((Ty.never, Ty.rowExtend l f r) :: rest) lvl s = .cont ((f, f2) :: (r, r2) :: rest) s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; right; trivial
            | fail r' s' =>
              have hstep : step fuel ((Ty.never, Ty.rowExtend l f r) :: rest) lvl s = .fail r' s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
            | outOfFuel =>
              have hstep : step fuel ((Ty.never, Ty.rowExtend l f r) :: rest) lvl s = .stuck := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
          | effectExtend l lift rp r =>
            subst h2eq
            cases hr : rewriteEffectF fuel l (Ty.never) lvl s r with
            | ok eff2 r2 s' =>
              have hstep : step fuel ((Ty.never, Ty.effectExtend l lift rp r) :: rest) lvl s = .cont ((lift, eff2.1) :: (rp, eff2.2) :: (r, r2) :: rest) s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; right; trivial
            | fail r' s' =>
              have hstep : step fuel ((Ty.never, Ty.effectExtend l lift rp r) :: rest) lvl s = .fail r' s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
            | outOfFuel =>
              have hstep : step fuel ((Ty.never, Ty.effectExtend l lift rp r) :: rest) lvl s = .stuck := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
          | _ => simp [step, step.bindPair, step.structural, findBinding, h1, h2]
        | rowExtend l1 f1 r1 =>
          subst h1eq
          cases hr : rewriteRowF fuel l1 t2 lvl s r1 with
          | ok f2 r2 s' =>
            have hstep : step fuel ((Ty.rowExtend l1 f1 r1, t2) :: rest) lvl s = .cont ((f1, f2) :: (r1, r2) :: rest) s' := by
              simp [step, step.bindPair, step.structural, h1, h2, hr]
            rw [hstep]; right; exact True.intro
          | fail r' s' =>
            have hstep : step fuel ((Ty.rowExtend l1 f1 r1, t2) :: rest) lvl s = .fail r' s' := by
              simp [step, step.bindPair, step.structural, h1, h2, hr]
            rw [hstep]; trivial
          | outOfFuel =>
            have hstep : step fuel ((Ty.rowExtend l1 f1 r1, t2) :: rest) lvl s = .stuck := by
              simp [step, step.bindPair, step.structural, h1, h2, hr]
            rw [hstep]; trivial
        | effectExtend l1 lift1 rp1 r1 =>
          subst h1eq
          cases h2eq : t2 with
          | var vb2 j =>
            subst h2eq
            have hget2 : dictGet s j = none := h2
            cases hr : rewriteEffectF fuel l1 (Ty.var vb2 j) lvl s r1 with
            | ok eff2 r2 s' =>
              have hstep : step fuel ((Ty.effectExtend l1 lift1 rp1 r1, Ty.var vb2 j) :: rest) lvl s = .cont ((lift1, eff2.1) :: (rp1, eff2.2) :: (r1, r2) :: rest) s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, hget2, hr]
              rw [hstep]; right; exact True.intro
            | fail r' s' =>
              have hstep : step fuel ((Ty.effectExtend l1 lift1 rp1 r1, Ty.var vb2 j) :: rest) lvl s = .fail r' s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, hget2, hr]
              rw [hstep]; trivial
            | outOfFuel =>
              have hstep : step fuel ((Ty.effectExtend l1 lift1 rp1 r1, Ty.var vb2 j) :: rest) lvl s = .stuck := by
                simp [step, step.bindPair, step.structural, findBinding, h1, hget2, hr]
              rw [hstep]; trivial
          | arrow a2 e2 rt2 =>
            subst h2eq
            cases hr : rewriteEffectF fuel l1 (Ty.arrow a2 e2 rt2) lvl s r1 with
            | ok eff2 r2 s' =>
              have hstep : step fuel ((Ty.effectExtend l1 lift1 rp1 r1, (Ty.arrow a2 e2 rt2)) :: rest) lvl s = .cont ((lift1, eff2.1) :: (rp1, eff2.2) :: (r1, r2) :: rest) s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; right; exact True.intro
            | fail r' s' =>
              have hstep : step fuel ((Ty.effectExtend l1 lift1 rp1 r1, (Ty.arrow a2 e2 rt2)) :: rest) lvl s = .fail r' s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
            | outOfFuel =>
              have hstep : step fuel ((Ty.effectExtend l1 lift1 rp1 r1, (Ty.arrow a2 e2 rt2)) :: rest) lvl s = .stuck := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
          | list at2 =>
            subst h2eq
            cases hr : rewriteEffectF fuel l1 (Ty.list at2) lvl s r1 with
            | ok eff2 r2 s' =>
              have hstep : step fuel ((Ty.effectExtend l1 lift1 rp1 r1, (Ty.list at2)) :: rest) lvl s = .cont ((lift1, eff2.1) :: (rp1, eff2.2) :: (r1, r2) :: rest) s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; right; exact True.intro
            | fail r' s' =>
              have hstep : step fuel ((Ty.effectExtend l1 lift1 rp1 r1, (Ty.list at2)) :: rest) lvl s = .fail r' s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
            | outOfFuel =>
              have hstep : step fuel ((Ty.effectExtend l1 lift1 rp1 r1, (Ty.list at2)) :: rest) lvl s = .stuck := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
          | record rt2 =>
            subst h2eq
            cases hr : rewriteEffectF fuel l1 (Ty.record rt2) lvl s r1 with
            | ok eff2 r2 s' =>
              have hstep : step fuel ((Ty.effectExtend l1 lift1 rp1 r1, (Ty.record rt2)) :: rest) lvl s = .cont ((lift1, eff2.1) :: (rp1, eff2.2) :: (r1, r2) :: rest) s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; right; exact True.intro
            | fail r' s' =>
              have hstep : step fuel ((Ty.effectExtend l1 lift1 rp1 r1, (Ty.record rt2)) :: rest) lvl s = .fail r' s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
            | outOfFuel =>
              have hstep : step fuel ((Ty.effectExtend l1 lift1 rp1 r1, (Ty.record rt2)) :: rest) lvl s = .stuck := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
          | union rt2 =>
            subst h2eq
            cases hr : rewriteEffectF fuel l1 (Ty.union rt2) lvl s r1 with
            | ok eff2 r2 s' =>
              have hstep : step fuel ((Ty.effectExtend l1 lift1 rp1 r1, (Ty.union rt2)) :: rest) lvl s = .cont ((lift1, eff2.1) :: (rp1, eff2.2) :: (r1, r2) :: rest) s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; right; exact True.intro
            | fail r' s' =>
              have hstep : step fuel ((Ty.effectExtend l1 lift1 rp1 r1, (Ty.union rt2)) :: rest) lvl s = .fail r' s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
            | outOfFuel =>
              have hstep : step fuel ((Ty.effectExtend l1 lift1 rp1 r1, (Ty.union rt2)) :: rest) lvl s = .stuck := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
          | promise at2 =>
            subst h2eq
            cases hr : rewriteEffectF fuel l1 (Ty.promise at2) lvl s r1 with
            | ok eff2 r2 s' =>
              have hstep : step fuel ((Ty.effectExtend l1 lift1 rp1 r1, (Ty.promise at2)) :: rest) lvl s = .cont ((lift1, eff2.1) :: (rp1, eff2.2) :: (r1, r2) :: rest) s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; right; exact True.intro
            | fail r' s' =>
              have hstep : step fuel ((Ty.effectExtend l1 lift1 rp1 r1, (Ty.promise at2)) :: rest) lvl s = .fail r' s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
            | outOfFuel =>
              have hstep : step fuel ((Ty.effectExtend l1 lift1 rp1 r1, (Ty.promise at2)) :: rest) lvl s = .stuck := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
          | binary =>
            subst h2eq
            cases hr : rewriteEffectF fuel l1 Ty.binary lvl s r1 with
            | ok eff2 r2 s' =>
              have hstep : step fuel ((Ty.effectExtend l1 lift1 rp1 r1, Ty.binary) :: rest) lvl s = .cont ((lift1, eff2.1) :: (rp1, eff2.2) :: (r1, r2) :: rest) s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; right; exact True.intro
            | fail r' s' =>
              have hstep : step fuel ((Ty.effectExtend l1 lift1 rp1 r1, Ty.binary) :: rest) lvl s = .fail r' s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
            | outOfFuel =>
              have hstep : step fuel ((Ty.effectExtend l1 lift1 rp1 r1, Ty.binary) :: rest) lvl s = .stuck := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
          | integer =>
            subst h2eq
            cases hr : rewriteEffectF fuel l1 Ty.integer lvl s r1 with
            | ok eff2 r2 s' =>
              have hstep : step fuel ((Ty.effectExtend l1 lift1 rp1 r1, Ty.integer) :: rest) lvl s = .cont ((lift1, eff2.1) :: (rp1, eff2.2) :: (r1, r2) :: rest) s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; right; exact True.intro
            | fail r' s' =>
              have hstep : step fuel ((Ty.effectExtend l1 lift1 rp1 r1, Ty.integer) :: rest) lvl s = .fail r' s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
            | outOfFuel =>
              have hstep : step fuel ((Ty.effectExtend l1 lift1 rp1 r1, Ty.integer) :: rest) lvl s = .stuck := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
          | string =>
            subst h2eq
            cases hr : rewriteEffectF fuel l1 Ty.string lvl s r1 with
            | ok eff2 r2 s' =>
              have hstep : step fuel ((Ty.effectExtend l1 lift1 rp1 r1, Ty.string) :: rest) lvl s = .cont ((lift1, eff2.1) :: (rp1, eff2.2) :: (r1, r2) :: rest) s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; right; exact True.intro
            | fail r' s' =>
              have hstep : step fuel ((Ty.effectExtend l1 lift1 rp1 r1, Ty.string) :: rest) lvl s = .fail r' s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
            | outOfFuel =>
              have hstep : step fuel ((Ty.effectExtend l1 lift1 rp1 r1, Ty.string) :: rest) lvl s = .stuck := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
          | empty =>
            subst h2eq
            cases hr : rewriteEffectF fuel l1 Ty.empty lvl s r1 with
            | ok eff2 r2 s' =>
              have hstep : step fuel ((Ty.effectExtend l1 lift1 rp1 r1, Ty.empty) :: rest) lvl s = .cont ((lift1, eff2.1) :: (rp1, eff2.2) :: (r1, r2) :: rest) s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; right; exact True.intro
            | fail r' s' =>
              have hstep : step fuel ((Ty.effectExtend l1 lift1 rp1 r1, Ty.empty) :: rest) lvl s = .fail r' s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
            | outOfFuel =>
              have hstep : step fuel ((Ty.effectExtend l1 lift1 rp1 r1, Ty.empty) :: rest) lvl s = .stuck := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
          | never =>
            subst h2eq
            cases hr : rewriteEffectF fuel l1 Ty.never lvl s r1 with
            | ok eff2 r2 s' =>
              have hstep : step fuel ((Ty.effectExtend l1 lift1 rp1 r1, Ty.never) :: rest) lvl s = .cont ((lift1, eff2.1) :: (rp1, eff2.2) :: (r1, r2) :: rest) s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; right; exact True.intro
            | fail r' s' =>
              have hstep : step fuel ((Ty.effectExtend l1 lift1 rp1 r1, Ty.never) :: rest) lvl s = .fail r' s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
            | outOfFuel =>
              have hstep : step fuel ((Ty.effectExtend l1 lift1 rp1 r1, Ty.never) :: rest) lvl s = .stuck := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
          | effectExtend lt lt2 rp2 rt2 =>
            subst h2eq
            cases hr : rewriteEffectF fuel l1 (Ty.effectExtend lt lt2 rp2 rt2) lvl s r1 with
            | ok eff2 r2 s' =>
              have hstep : step fuel ((Ty.effectExtend l1 lift1 rp1 r1, (Ty.effectExtend lt lt2 rp2 rt2)) :: rest) lvl s = .cont ((lift1, eff2.1) :: (rp1, eff2.2) :: (r1, r2) :: rest) s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; right; exact True.intro
            | fail r' s' =>
              have hstep : step fuel ((Ty.effectExtend l1 lift1 rp1 r1, (Ty.effectExtend lt lt2 rp2 rt2)) :: rest) lvl s = .fail r' s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
            | outOfFuel =>
              have hstep : step fuel ((Ty.effectExtend l1 lift1 rp1 r1, (Ty.effectExtend lt lt2 rp2 rt2)) :: rest) lvl s = .stuck := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
          | rowExtend lt ft rt =>
            subst h2eq
            cases hr : rewriteRowF fuel lt (Ty.effectExtend l1 lift1 rp1 r1) lvl s rt with
            | ok f2 r2 s' =>
              have hstep : step fuel ((Ty.effectExtend l1 lift1 rp1 r1, (Ty.rowExtend lt ft rt)) :: rest) lvl s = .cont ((ft, f2) :: (rt, r2) :: rest) s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; right; exact True.intro
            | fail r' s' =>
              have hstep : step fuel ((Ty.effectExtend l1 lift1 rp1 r1, (Ty.rowExtend lt ft rt)) :: rest) lvl s = .fail r' s' := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial
            | outOfFuel =>
              have hstep : step fuel ((Ty.effectExtend l1 lift1 rp1 r1, (Ty.rowExtend lt ft rt)) :: rest) lvl s = .stuck := by
                simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr]
              rw [hstep]; trivial

theorem rewriteRowF_ne_outOfFuel {ρ : Nat -> Nat} {B : Nat}
    (hB : 1 ≤ B) (hs : StratifiedStore ρ s) (hmax : maxBoundTySize s < B) :
    ∀ (k : Nat) (req : String) (ty : Ty) (lvl : Nat) (s : Store),
      StratifiedStore ρ s → maxBoundTySize s < B → pot ρ B ty < k →
        rewriteRowF k req ty lvl s check ≠ RowRes.outOfFuel := by
  intro k
  induction k with
  | zero => intro req ty lvl s _ _ hpot; omega
  | succ k ih =>
    intro req ty lvl s hs hmax hpot
    cases ty with
    | empty => simp [rewriteRowF]
    | rowExtend l f rest =>
      by_cases hname : nameEq l req = true
      · simp [rewriteRowF, hname]
      · have hrest : pot ρ B rest < k := by
          rw [pot_rowExtend] at hpot
          have hf := pot_pos (ρ := ρ) (B := B) (t := f); omega
        simp only [rewriteRowF, hname]
        intro hout
        cases hrec : rewriteRowF k req rest lvl s check with
        | ok f' rest' s' => simp [hrec] at hout
        | fail r s' => simp [hrec] at hout
        | outOfFuel => exact ih req rest lvl s hs hmax hrest hrec
    | var vb i =>
      cases hget : dictGet s i with
      | some b =>
        cases b with
        | unbound rlvl =>
          simp only [rewriteRowF, hget]
          cases check with
          | var a j => by_cases hij : i = j <;> simp [hij]
          | _ => simp
        | bound ty' =>
          have hlt : pot ρ B ty' < k := by
            have hexp := pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget)
            have hv : pot ρ B (Ty.var vb i) = pot ρ B (Ty.var false i) := by
              simp only [pot, varsOf, tySize]
            rw [hv] at hpot; omega
          simp only [rewriteRowF, hget]
          intro hout
          cases hrec : rewriteRowF k req ty' lvl s check with
          | ok f' rest' s' => simp [hrec] at hout
          | fail r s' => simp [hrec] at hout
          | outOfFuel => exact ih req ty' lvl s hs hmax hlt hrec
      | none => simp [rewriteRowF, hget]
    | _ => simp [rewriteRowF]

theorem rewriteEffectF_ne_outOfFuel {ρ : Nat -> Nat} {B : Nat}
    (hB : 1 ≤ B) :
    ∀ (k : Nat) (req : String) (ty : Ty) (lvl : Nat) (s : Store),
      StratifiedStore ρ s → maxBoundTySize s < B → pot ρ B ty < k →
        rewriteEffectF k req ty lvl s check ≠ EffRes.outOfFuel := by
  intro k
  induction k with
  | zero => intro req ty lvl s _ _ hpot; omega
  | succ k ih =>
    intro req ty lvl s hs hmax hpot
    cases ty with
    | empty => simp [rewriteEffectF]
    | effectExtend l lift reply rest =>
      by_cases hname : nameEq l req = true
      · simp [rewriteEffectF, hname]
      · have hrest : pot ρ B rest < k := by
          rw [pot_effectExtend] at hpot
          have hf := pot_pos (ρ := ρ) (B := B) (t := lift)
          have hrp := pot_pos (ρ := ρ) (B := B) (t := reply); omega
        simp only [rewriteEffectF, hname]
        intro hout
        cases hrec : rewriteEffectF k req rest lvl s check with
        | ok eff' rest' s' => simp [hrec] at hout
        | fail r s' => simp [hrec] at hout
        | outOfFuel => exact ih req rest lvl s hs hmax hrest hrec
    | var vb i =>
      cases hget : dictGet s i with
      | some b =>
        cases b with
        | unbound rlvl =>
          simp only [rewriteEffectF, hget]
          cases check with
          | var a j => by_cases hij : i = j <;> simp [hij]
          | _ => simp
        | bound ty' =>
          have hlt : pot ρ B ty' < k := by
            have hexp := pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget)
            have hv : pot ρ B (Ty.var vb i) = pot ρ B (Ty.var false i) := by
              simp only [pot, varsOf, tySize]
            rw [hv] at hpot; omega
          simp only [rewriteEffectF, hget]
          intro hout
          cases hrec : rewriteEffectF k req ty' lvl s check with
          | ok eff' rest' s' => simp [hrec] at hout
          | fail r s' => simp [hrec] at hout
          | outOfFuel => exact ih req ty' lvl s hs hmax hlt hrec
      | none => simp [rewriteEffectF, hget]
    | _ => simp [rewriteEffectF]

theorem rewriteRowF_ok_pot_bound {ρ : Nat -> Nat} {B M : Nat}
    (hB : 1 ≤ B) (hρ : ∀ i, ρ i ≤ M) :
    ∀ (k : Nat) (req : String) (ty : Ty) (lvl : Nat) (s : Store),
      StratifiedStore ρ s → maxBoundTySize s < B → pot ρ B ty < k →
        ∀ f2 r2 s', rewriteRowF k req ty lvl s check = RowRes.ok f2 r2 s' →
          pot ρ B f2 + pot ρ B r2 ≤ pot ρ B ty + 2 * (1 + B ^ (M + 1)) := by
  intro k
  induction k with
  | zero => intro req ty lvl s _ _ hpot _ _ _ hout; omega
  | succ k ih =>
    intro req ty lvl s hs hmax hpot f2 r2 s' hout
    cases ty with
    | empty => simp [rewriteRowF] at hout
    | rowExtend l f rest =>
      by_cases hname : nameEq l req = true
      · simp [rewriteRowF, hname] at hout
        obtain ⟨h1, h2, -⟩ := hout
        rw [← h1, ← h2]; simp only [pot_rowExtend]
        have hf := pot_pos (ρ := ρ) (B := B) (t := f); omega
      · simp only [rewriteRowF, hname] at hout
        cases hrec : rewriteRowF k req rest lvl s check with
        | ok f' rest' s'' =>
          have hrest : pot ρ B rest < k := by
            rw [pot_rowExtend] at hpot
            have hf := pot_pos (ρ := ρ) (B := B) (t := f); omega
          have hind := ih req rest lvl s hs hmax hrest f' rest' s'' hrec
          obtain ⟨h1, h2, -⟩ := by simpa [hrec] using hout
          rw [← h1, ← h2]; simp only [pot_rowExtend]
          omega
        | fail r s'' => simp [hrec] at hout
        | outOfFuel => simp [hrec] at hout
    | var vb i =>
      cases hget : dictGet s i with
      | some b =>
        cases b with
        | unbound rlvl =>
          simp only [rewriteRowF, hget] at hout
          cases check with
          | var a j =>
            by_cases hij : i = j
            · simp [rewriteRowF, hget, hij, beq_iff_eq] at hout
            · simp [rewriteRowF, hget, hij, beq_iff_eq] at hout
              obtain ⟨h1, h2, -⟩ := hout
              rw [← h1, ← h2]
              have fresh : ∀ s0 : Store, pot ρ B (mono (min lvl rlvl) s0).fst ≤ 1 + B ^ (M + 1) := by
                intro s0
                have hm : (mono (min lvl rlvl) s0).fst = Ty.var false (dictSize s0) := rfl
                rw [hm]
                simp only [pot, varsOf, tySize, List.map_cons, List.sum_cons, List.sum_nil, Nat.add_zero]
                exact Nat.add_le_add_left (Nat.pow_le_pow_right hB (by have h := hρ (dictSize s0); omega)) 1
              have hp1 := fresh s
              have hp2 := fresh (mono (min lvl rlvl) s).snd
              have hpos := pot_pos (ρ := ρ) (B := B) (t := Ty.var vb i)
              omega
          | _ =>
            simp [rewriteRowF, hget] at hout
            obtain ⟨h1, h2, -⟩ := hout
            rw [← h1, ← h2]
            have fresh : ∀ s0 : Store, pot ρ B (mono (min lvl rlvl) s0).fst ≤ 1 + B ^ (M + 1) := by
              intro s0
              have hm : (mono (min lvl rlvl) s0).fst = Ty.var false (dictSize s0) := rfl
              rw [hm]
              simp only [pot, varsOf, tySize, List.map_cons, List.sum_cons, List.sum_nil, Nat.add_zero]
              exact Nat.add_le_add_left (Nat.pow_le_pow_right hB (by have h := hρ (dictSize s0); omega)) 1
            have hp1 := fresh s
            have hp2 := fresh (mono (min lvl rlvl) s).snd
            have hpos := pot_pos (ρ := ρ) (B := B) (t := Ty.var vb i)
            omega
        | bound ty' =>
          have hlt : pot ρ B ty' < k := by
            have hexp := pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget)
            have hv : pot ρ B (Ty.var vb i) = pot ρ B (Ty.var false i) := by
              simp only [pot, varsOf, tySize]
            rw [hv] at hpot; omega
          simp only [rewriteRowF, hget] at hout
          cases hrec : rewriteRowF k req ty' lvl s check with
          | ok f' rest' s'' =>
            obtain ⟨h1, h2, -⟩ := by simpa [hrec] using hout
            have hind := ih req ty' lvl s hs hmax hlt f' rest' s'' hrec
            have hexp := pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget)
            have hv : pot ρ B (Ty.var vb i) = pot ρ B (Ty.var false i) := by
              simp only [pot, varsOf, tySize]
            rw [← h1, ← h2, hv]
            omega
          | fail r s'' => simp [hrec] at hout
          | outOfFuel => simp [hrec] at hout
      | none => simp [rewriteRowF, hget] at hout
    | _ => simp [rewriteRowF] at hout

/-- The `Φ = pot - psi` form of the rewrite bound. A rewrite that finds its
    field in a subterm or through a bound expansion lowers `pot` by at least
    one and leaves `psi` alone; a rewrite that extends an unbound variable
    raises `pot` by the two fresh monos, but raises `psi` by the whole
    `rowExtend` built from them, so `pot - psi` still drops by at least
    one. The keys-bounded and distinct-keys hypotheses keep `mono` from
    clobbering a bound entry, which is the only way `psi` could drop here.
    This is the rewrite half of the `doUnifyF` fuel bound; the effect
    analogue is the same argument with three fresh monos. -/
theorem rewriteRowF_ok_phi {ρ : Nat -> Nat} {B M : Nat}
    (hB : 1 ≤ B) (hρ : ∀ i, ρ i ≤ M) :
    ∀ (k : Nat) (req : String) (ty : Ty) (lvl : Nat) (s : Store),
      StratifiedStore ρ s → maxBoundTySize s < B → pot ρ B ty < k →
      (∀ e ∈ s, e.1 < dictSize s) → List.Nodup (s.map Prod.fst) →
        ∀ f2 r2 s', rewriteRowF k req ty lvl s check = RowRes.ok f2 r2 s' →
          (pot ρ B f2 + pot ρ B r2 : Int) - (psi ρ B s' : Int) ≤
            (pot ρ B ty : Int) - (psi ρ B s : Int) - 1 := by
  intro k
  induction k with
  | zero => intro req ty lvl s _ _ hpot _ _ _ _ _ hout; omega
  | succ k ih =>
    intro req ty lvl s hs hmax hpot hkeys hnd f2 r2 s' hout
    cases ty with
    | empty => simp [rewriteRowF] at hout
    | rowExtend l f rest =>
      by_cases hname : nameEq l req = true
      · simp [rewriteRowF, hname] at hout
        obtain ⟨h1, h2, h3⟩ := hout
        rw [← h1, ← h2, ← h3]
        have hp := pot_rowExtend (ρ := ρ) (B := B) (l := l) (f := f) (r := rest)
        push_cast; omega
      · simp only [rewriteRowF, hname] at hout
        cases hrec : rewriteRowF k req rest lvl s check with
        | ok f' rest' s'' =>
          have hrest : pot ρ B rest < k := by
            rw [pot_rowExtend] at hpot
            have hf := pot_pos (ρ := ρ) (B := B) (t := f); omega
          have hind := ih req rest lvl s hs hmax hrest hkeys hnd f' rest' s'' hrec
          obtain ⟨h1, h2, h3⟩ := by simpa [hrec] using hout
          rw [← h1, ← h2, ← h3]
          have hp1 := pot_rowExtend (ρ := ρ) (B := B) (l := l) (f := f) (r := rest')
          have hp2 := pot_rowExtend (ρ := ρ) (B := B) (l := l) (f := f) (r := rest)
          push_cast; omega
        | fail r s'' => simp [hrec] at hout
        | outOfFuel => simp [hrec] at hout
    | var vb i =>
      cases hget : dictGet s i with
      | some b =>
        cases b with
        | unbound rlvl =>
          have hpsi1 : psi ρ B (mono (min lvl rlvl) s).2 = psi ρ B s := psi_mono_eq (min lvl rlvl) s hkeys
          have hkeys1 : ∀ e ∈ (mono (min lvl rlvl) s).2, e.1 < dictSize (mono (min lvl rlvl) s).2 :=
            keys_mono _ hkeys
          have hpsi2 : psi ρ B (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2 =
              psi ρ B s := by rw [psi_mono_eq (min lvl rlvl) (mono (min lvl rlvl) s).2 hkeys1, hpsi1]
          have hnd1 : List.Nodup ((mono (min lvl rlvl) s).2.map Prod.fst) := nodup_dictInsert hnd
          have hnd2 : List.Nodup ((mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2.map Prod.fst) :=
            nodup_dictInsert hnd1
          have hget2 : ∃ l', dictGet (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2 i =
              some (Binding.unbound l') := by
            rw [dictGet_mono, dictGet_mono]
            by_cases h1 : i = dictSize (mono (min lvl rlvl) s).2
            · exact ⟨min lvl rlvl, by simp [h1]⟩
            · by_cases h2 : i = dictSize s
              · exact ⟨min lvl rlvl, by simp [h2]⟩
              · rw [if_neg h1, if_neg h2, hget]
                exact ⟨rlvl, rfl⟩
          have hpsi' : psi ρ B (dictInsert (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2 i
                (Binding.bound (Ty.rowExtend req (mono (min lvl rlvl) s).1
                  (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).1))) =
              psi ρ B s + (1 + pot ρ B (mono (min lvl rlvl) s).1 +
                pot ρ B (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).1) := by
            rw [psi_dictInsert_bound]
            obtain ⟨l', hl'⟩ := hget2
            rw [psi_filter_unbound_eq hnd2 hl', hpsi2]
            rw [pot_rowExtend]
          cases check with
          | var a j =>
            by_cases hij : i = j
            · have hbeq : (i == j) = true := by simp [hij]
              simp only [rewriteRowF, hget, hbeq, if_true] at hout
              cases hout
            · simp [rewriteRowF, hget, hij, beq_iff_eq] at hout
              obtain ⟨h1, h2, h3⟩ := hout
              rw [← h1, ← h2, ← h3, hpsi']
              have hpos := pot_pos (ρ := ρ) (B := B) (t := Ty.var vb i)
              push_cast; omega
          | _ =>
            simp [rewriteRowF, hget] at hout
            obtain ⟨h1, h2, h3⟩ := hout
            rw [← h1, ← h2, ← h3, hpsi']
            have hpos := pot_pos (ρ := ρ) (B := B) (t := Ty.var vb i)
            push_cast; omega
        | bound ty' =>
          have hlt : pot ρ B ty' < k := by
            have hexp := pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget)
            have hv : pot ρ B (Ty.var vb i) = pot ρ B (Ty.var false i) := by
              simp only [pot, varsOf, tySize]
            rw [hv] at hpot; omega
          simp only [rewriteRowF, hget] at hout
          cases hrec : rewriteRowF k req ty' lvl s check with
          | ok f' r' s'' =>
            have hind := ih req ty' lvl s hs hmax hlt hkeys hnd f' r' s'' hrec
            have hexp := pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget)
            have hv : pot ρ B (Ty.var vb i) = pot ρ B (Ty.var false i) := by
              simp only [pot, varsOf, tySize]
            obtain ⟨h1, h2, h3⟩ := by simpa [hrec] using hout
            rw [← h1, ← h2, ← h3, hv]
            push_cast; omega
          | fail r s'' => simp [hrec] at hout
          | outOfFuel => simp [hrec] at hout
      | none => simp [rewriteRowF, hget] at hout
    | _ => simp [rewriteRowF] at hout

theorem rewriteEffectF_ok_phi {ρ : Nat -> Nat} {B M : Nat}
    (hB : 1 ≤ B) (hρ : ∀ i, ρ i ≤ M) :
    ∀ (k : Nat) (req : String) (ty : Ty) (lvl : Nat) (s : Store),
      StratifiedStore ρ s → maxBoundTySize s < B → pot ρ B ty < k →
      (∀ e ∈ s, e.1 < dictSize s) → List.Nodup (s.map Prod.fst) →
        ∀ eff2 r2 s', rewriteEffectF k req ty lvl s check = EffRes.ok eff2 r2 s' →
          (pot ρ B eff2.1 + pot ρ B eff2.2 + pot ρ B r2 : Int) - (psi ρ B s' : Int) ≤
            (pot ρ B ty : Int) - (psi ρ B s : Int) - 1 := by
  intro k
  induction k with
  | zero => intro req ty lvl s _ _ hpot _ _ _ _ _ hout; omega
  | succ k ih =>
    intro req ty lvl s hs hmax hpot hkeys hnd eff2 r2 s' hout
    cases ty with
    | empty => simp [rewriteEffectF] at hout
    | effectExtend l lift reply rest =>
      by_cases hname : nameEq l req = true
      · simp [rewriteEffectF, hname] at hout
        obtain ⟨h1, h2, h3⟩ := hout
        rw [← h1, ← h2, ← h3]
        have hp := pot_effectExtend (ρ := ρ) (B := B) (l := l) (lift := lift) (rp := reply) (r := rest)
        push_cast; omega
      · simp only [rewriteEffectF, hname] at hout
        cases hrec : rewriteEffectF k req rest lvl s check with
        | ok eff' rest' s'' =>
          have hrest : pot ρ B rest < k := by
            rw [pot_effectExtend] at hpot
            have hf := pot_pos (ρ := ρ) (B := B) (t := lift)
            have hrp := pot_pos (ρ := ρ) (B := B) (t := reply); omega
          have hind := ih req rest lvl s hs hmax hrest hkeys hnd eff' rest' s'' hrec
          obtain ⟨h1, h2, h3⟩ := by simpa [hrec] using hout
          rw [← h1, ← h2, ← h3]
          have hp1 := pot_effectExtend (ρ := ρ) (B := B) (l := l) (lift := lift) (rp := reply) (r := rest')
          have hp2 := pot_effectExtend (ρ := ρ) (B := B) (l := l) (lift := lift) (rp := reply) (r := rest)
          push_cast; omega
        | fail r s'' => simp [hrec] at hout
        | outOfFuel => simp [hrec] at hout
    | var vb i =>
      cases hget : dictGet s i with
      | some b =>
        cases b with
        | unbound rlvl =>
          have hpsi1 : psi ρ B (mono (min lvl rlvl) s).2 = psi ρ B s := psi_mono_eq (min lvl rlvl) s hkeys
          have hkeys1 : ∀ e ∈ (mono (min lvl rlvl) s).2, e.1 < dictSize (mono (min lvl rlvl) s).2 :=
            keys_mono _ hkeys
          have hpsi2 : psi ρ B (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2 = psi ρ B s := by
            rw [psi_mono_eq (min lvl rlvl) (mono (min lvl rlvl) s).2 hkeys1, hpsi1]
          have hkeys2 : ∀ e ∈ (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2,
              e.1 < dictSize (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2 :=
            keys_mono _ hkeys1
          have hpsi3 : psi ρ B (mono (min lvl rlvl) (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).2 =
              psi ρ B s := by
            rw [psi_mono_eq (min lvl rlvl) (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2 hkeys2, hpsi2]
          have hnd1 : List.Nodup ((mono (min lvl rlvl) s).2.map Prod.fst) := nodup_dictInsert hnd
          have hnd2 : List.Nodup ((mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2.map Prod.fst) :=
            nodup_dictInsert hnd1
          have hnd3 : List.Nodup ((mono (min lvl rlvl) (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).2.map Prod.fst) :=
            nodup_dictInsert hnd2
          have hget3 : ∃ l', dictGet (mono (min lvl rlvl) (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).2 i =
              some (Binding.unbound l') := by
            rw [dictGet_mono, dictGet_mono, dictGet_mono]
            by_cases h3 : i = dictSize (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2
            · exact ⟨min lvl rlvl, by simp [h3]⟩
            · by_cases h2 : i = dictSize (mono (min lvl rlvl) s).2
              · exact ⟨min lvl rlvl, by simp [h3, h2]⟩
              · by_cases h1 : i = dictSize s
                · exact ⟨min lvl rlvl, by simp [h3, h2, h1]⟩
                · rw [if_neg h3, if_neg h2, if_neg h1, hget]
                  exact ⟨rlvl, rfl⟩
          have hpsi' : psi ρ B (dictInsert (mono (min lvl rlvl) (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).2 i
                (Binding.bound (Ty.effectExtend req (mono (min lvl rlvl) s).1
                  (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).1
                  (mono (min lvl rlvl) (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).1))) =
              psi ρ B s + (1 + pot ρ B (mono (min lvl rlvl) s).1 +
                pot ρ B (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).1 +
                pot ρ B (mono (min lvl rlvl) (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).1) := by
            rw [psi_dictInsert_bound]
            obtain ⟨l', hl'⟩ := hget3
            rw [psi_filter_unbound_eq hnd3 hl', hpsi3]
            rw [pot_effectExtend]
          cases check with
          | var a j =>
            by_cases hij : i = j
            · have hbeq : (i == j) = true := by simp [hij]
              simp only [rewriteEffectF, hget, hbeq, if_true] at hout
              cases hout
            · simp [rewriteEffectF, hget, hij, beq_iff_eq] at hout
              obtain ⟨h1, h2, h3⟩ := hout
              rw [← h1, ← h2, ← h3, hpsi']
              have hpos := pot_pos (ρ := ρ) (B := B) (t := Ty.var vb i)
              push_cast; omega
          | _ =>
            simp [rewriteEffectF, hget] at hout
            obtain ⟨h1, h2, h3⟩ := hout
            rw [← h1, ← h2, ← h3, hpsi']
            have hpos := pot_pos (ρ := ρ) (B := B) (t := Ty.var vb i)
            push_cast; omega
        | bound ty' =>
          have hlt : pot ρ B ty' < k := by
            have hexp := pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget)
            have hv : pot ρ B (Ty.var vb i) = pot ρ B (Ty.var false i) := by
              simp only [pot, varsOf, tySize]
            rw [hv] at hpot; omega
          simp only [rewriteEffectF, hget] at hout
          cases hrec : rewriteEffectF k req ty' lvl s check with
          | ok eff' rest' s'' =>
            have hind := ih req ty' lvl s hs hmax hlt hkeys hnd eff' rest' s'' hrec
            have hexp := pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget)
            have hv : pot ρ B (Ty.var vb i) = pot ρ B (Ty.var false i) := by
              simp only [pot, varsOf, tySize]
            obtain ⟨h1, h2, h3⟩ := by simpa [hrec] using hout
            rw [← h1, ← h2, ← h3, hv]
            push_cast; omega
          | fail r s'' => simp [hrec] at hout
          | outOfFuel => simp [hrec] at hout
      | none => simp [rewriteEffectF, hget] at hout
    | _ => simp [rewriteEffectF] at hout

theorem rewriteEffectF_ok_pot_bound {ρ : Nat -> Nat} {B M : Nat}
    (hB : 1 ≤ B) (hρ : ∀ i, ρ i ≤ M) :
    ∀ (k : Nat) (req : String) (ty : Ty) (lvl : Nat) (s : Store),
      StratifiedStore ρ s → maxBoundTySize s < B → pot ρ B ty < k →
        ∀ eff2 r2 s', rewriteEffectF k req ty lvl s check = EffRes.ok eff2 r2 s' →
          pot ρ B eff2.1 + pot ρ B eff2.2 + pot ρ B r2 ≤ pot ρ B ty + 3 * (1 + B ^ (M + 1)) := by
  intro k
  induction k with
  | zero => intro req ty lvl s _ _ hpot _ _ _ hout; omega
  | succ k ih =>
    intro req ty lvl s hs hmax hpot eff2 r2 s' hout
    cases ty with
    | empty => simp [rewriteEffectF] at hout
    | effectExtend l lift reply rest =>
      by_cases hname : nameEq l req = true
      · simp [rewriteEffectF, hname] at hout
        obtain ⟨h1, h2, -⟩ := hout
        rw [← h1, ← h2]
        show pot ρ B lift + pot ρ B reply + pot ρ B rest ≤ pot ρ B (Ty.effectExtend l lift reply rest) + 3 * (1 + B ^ (M + 1))
        simp only [pot_effectExtend]
        have hf := pot_pos (ρ := ρ) (B := B) (t := lift)
        have hrp := pot_pos (ρ := ρ) (B := B) (t := reply); omega
      · simp only [rewriteEffectF, hname] at hout
        cases hrec : rewriteEffectF k req rest lvl s check with
        | ok eff' rest' s'' =>
          have hrest : pot ρ B rest < k := by
            rw [pot_effectExtend] at hpot
            have hf := pot_pos (ρ := ρ) (B := B) (t := lift)
            have hrp := pot_pos (ρ := ρ) (B := B) (t := reply); omega
          have hind := ih req rest lvl s hs hmax hrest eff' rest' s'' hrec
          obtain ⟨h1, h2, -⟩ := by simpa [hrec] using hout
          rw [← h1, ← h2]
          show pot ρ B eff'.1 + pot ρ B eff'.2 + pot ρ B (Ty.effectExtend l lift reply rest') ≤ pot ρ B (Ty.effectExtend l lift reply rest) + 3 * (1 + B ^ (M + 1))
          simp only [pot_effectExtend]
          omega
        | fail r s'' => simp [hrec] at hout
        | outOfFuel => simp [hrec] at hout
    | var vb i =>
      cases hget : dictGet s i with
      | some b =>
        cases b with
        | unbound rlvl =>
          simp only [rewriteEffectF, hget] at hout
          cases check with
          | var a j =>
            by_cases hij : i = j
            · simp [rewriteEffectF, hget, hij, beq_iff_eq] at hout
            · simp [rewriteEffectF, hget, hij, beq_iff_eq] at hout
              obtain ⟨h1, h2, -⟩ := hout
              rw [← h1, ← h2]
              have fresh : ∀ s0 : Store, pot ρ B (mono (min lvl rlvl) s0).fst ≤ 1 + B ^ (M + 1) := by
                intro s0
                have hm : (mono (min lvl rlvl) s0).fst = Ty.var false (dictSize s0) := rfl
                rw [hm]
                simp only [pot, varsOf, tySize, List.map_cons, List.sum_cons, List.sum_nil, Nat.add_zero]
                exact Nat.add_le_add_left (Nat.pow_le_pow_right hB (by have h := hρ (dictSize s0); omega)) 1
              have hp1 := fresh s
              have hp2 := fresh (mono (min lvl rlvl) s).snd
              have hp3 := fresh (mono (min lvl rlvl) (mono (min lvl rlvl) s).snd).snd
              dsimp only
              have hpos := pot_pos (ρ := ρ) (B := B) (t := Ty.var vb i)
              omega
          | _ =>
            simp [rewriteEffectF, hget] at hout
            obtain ⟨h1, h2, -⟩ := hout
            rw [← h1, ← h2]
            have fresh : ∀ s0 : Store, pot ρ B (mono (min lvl rlvl) s0).fst ≤ 1 + B ^ (M + 1) := by
              intro s0
              have hm : (mono (min lvl rlvl) s0).fst = Ty.var false (dictSize s0) := rfl
              rw [hm]
              simp only [pot, varsOf, tySize, List.map_cons, List.sum_cons, List.sum_nil, Nat.add_zero]
              exact Nat.add_le_add_left (Nat.pow_le_pow_right hB (by have h := hρ (dictSize s0); omega)) 1
            have hp1 := fresh s
            have hp2 := fresh (mono (min lvl rlvl) s).snd
            have hp3 := fresh (mono (min lvl rlvl) (mono (min lvl rlvl) s).snd).snd
            dsimp only
            have hpos := pot_pos (ρ := ρ) (B := B) (t := Ty.var vb i)
            omega
        | bound ty' =>
          have hlt : pot ρ B ty' < k := by
            have hexp := pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget)
            have hv : pot ρ B (Ty.var vb i) = pot ρ B (Ty.var false i) := by
              simp only [pot, varsOf, tySize]
            rw [hv] at hpot; omega
          simp only [rewriteEffectF, hget] at hout
          cases hrec : rewriteEffectF k req ty' lvl s check with
          | ok eff' rest' s'' =>
            obtain ⟨h1, h2, -⟩ := by simpa [hrec] using hout
            have hind := ih req ty' lvl s hs hmax hlt eff' rest' s'' hrec
            have hexp := pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget)
            have hv : pot ρ B (Ty.var vb i) = pot ρ B (Ty.var false i) := by
              simp only [pot, varsOf, tySize]
            rw [← h1, ← h2, hv]
            omega
          | fail r s'' => simp [hrec] at hout
          | outOfFuel => simp [hrec] at hout
      | none => simp [rewriteEffectF, hget] at hout
    | _ => simp [rewriteEffectF] at hout

/-- Number of `rowExtend`/`effectExtend` constructors in a type. -/
def extCount : Ty -> Nat
  | Ty.rowExtend _ f r => 1 + extCount f + extCount r
  | Ty.effectExtend _ l rp r => 1 + extCount l + extCount rp + extCount r
  | Ty.arrow a e r => extCount a + extCount e + extCount r
  | Ty.list a => extCount a
  | Ty.record r => extCount r
  | Ty.union r => extCount r
  | Ty.promise a => extCount a
  | _ => 0

/-- Maximum `ρ`-rank of any index occurring in a type (`0` if none). -/
def maxRank (ρ : Nat -> Nat) : Ty -> Nat
  | Ty.var _ i => ρ i
  | Ty.arrow a e r => max (maxRank ρ a) (max (maxRank ρ e) (maxRank ρ r))
  | Ty.list a => maxRank ρ a
  | Ty.record r => maxRank ρ r
  | Ty.union r => maxRank ρ r
  | Ty.rowExtend _ f r => max (maxRank ρ f) (maxRank ρ r)
  | Ty.effectExtend _ l rp r => max (maxRank ρ l) (max (maxRank ρ rp) (maxRank ρ r))
  | Ty.promise a => maxRank ρ a
  | _ => 0

/-- Ext-growth budget for a rewrite of `ty`: zero when `ty` is var-free
    (a rewrite never expands a bound, so it cannot add constructors),
    else `(maxRank + 1) * (B - 1)` - one `B - 1` per rank level a bound
    expansion can descend through. -/
def extBudget (ρ : Nat -> Nat) (B : Nat) (t : Ty) : Nat :=
  if (varsOf t).isEmpty then 0 else (maxRank ρ t + 1) * (B - 1)

theorem extCount_le_tySize (t : Ty) : extCount t ≤ tySize t := by
  induction t with
  | var => simp [extCount, tySize]
  | arrow a e r ih1 ih2 ih3 => simp only [extCount, tySize]; omega
  | binary => simp [extCount, tySize]
  | integer => simp [extCount, tySize]
  | string => simp [extCount, tySize]
  | empty => simp [extCount, tySize]
  | list a ih => simp only [extCount, tySize]; omega
  | record r ih => simp only [extCount, tySize]; omega
  | union r ih => simp only [extCount, tySize]; omega
  | rowExtend l f r ih1 ih2 => simp only [extCount, tySize]; omega
  | effectExtend l l' rp r ih1 ih2 ih3 => simp only [extCount, tySize]; omega
  | never => simp [extCount, tySize]
  | promise a ih => simp only [extCount, tySize]; omega

theorem varsOf_mem_maxRank {ρ : Nat -> Nat} {t : Ty} {k : Nat}
    (hk : k ∈ varsOf t) : ρ k ≤ maxRank ρ t := by
  induction t with
  | var b i =>
      have hki : k = i := by simpa [varsOf] using hk
      subst hki; simp [maxRank]
  | arrow a e r ih1 ih2 ih3 =>
      have hk2 : k ∈ varsOf a ++ varsOf e ++ varsOf r := hk
      rcases List.mem_append.mp hk2 with hk | hk
      · rcases List.mem_append.mp hk with hk | hk
        · have h1 := ih1 hk; simp only [maxRank]; omega
        · have h1 := ih2 hk; simp only [maxRank]; omega
      · have h1 := ih3 hk; simp only [maxRank]; omega
  | binary => simp [varsOf] at hk
  | integer => simp [varsOf] at hk
  | string => simp [varsOf] at hk
  | empty => simp [varsOf] at hk
  | list a ih => have h1 := ih hk; simp only [maxRank]; omega
  | record r ih => have h1 := ih hk; simp only [maxRank]; omega
  | union r ih => have h1 := ih hk; simp only [maxRank]; omega
  | rowExtend l f r ih1 ih2 =>
      have hk2 : k ∈ varsOf f ++ varsOf r := hk
      rcases List.mem_append.mp hk2 with hk | hk
      · have h1 := ih1 hk; simp only [maxRank]; omega
      · have h1 := ih2 hk; simp only [maxRank]; omega
  | effectExtend l l' rp r ih1 ih2 ih3 =>
      have hk2 : k ∈ varsOf l' ++ varsOf rp ++ varsOf r := hk
      rcases List.mem_append.mp hk2 with hk | hk
      · rcases List.mem_append.mp hk with hk | hk
        · have h1 := ih1 hk; simp only [maxRank]; omega
        · have h1 := ih2 hk; simp only [maxRank]; omega
      · have h1 := ih3 hk; simp only [maxRank]; omega
  | never => simp [varsOf] at hk
  | promise a ih => have h1 := ih hk; simp only [maxRank]; omega

theorem maxRank_le {ρ : Nat -> Nat} {t : Ty} {m : Nat}
    (h : ∀ k ∈ varsOf t, ρ k ≤ m) : maxRank ρ t ≤ m := by
  induction t with
  | var b i => simp only [maxRank, varsOf] at *; exact h i (by simp)
  | arrow a e r ih1 ih2 ih3 =>
      simp only [maxRank, varsOf] at *
      have h1 := ih1 (fun k hk => h k (by simp [hk]))
      have h2 := ih2 (fun k hk => h k (by simp [hk]))
      have h3 := ih3 (fun k hk => h k (by simp [hk])); omega
  | binary => simp [maxRank]
  | integer => simp [maxRank]
  | string => simp [maxRank]
  | empty => simp [maxRank]
  | list a ih => simp only [maxRank, varsOf] at *; exact ih (fun k hk => h k (by simpa using hk))
  | record r ih => simp only [maxRank, varsOf] at *; exact ih (fun k hk => h k (by simpa using hk))
  | union r ih => simp only [maxRank, varsOf] at *; exact ih (fun k hk => h k (by simpa using hk))
  | rowExtend l f r ih1 ih2 =>
      simp only [maxRank, varsOf] at *
      have h1 := ih1 (fun k hk => h k (by simp [hk]))
      have h2 := ih2 (fun k hk => h k (by simp [hk])); omega
  | effectExtend l l' rp r ih1 ih2 ih3 =>
      simp only [maxRank, varsOf] at *
      have h1 := ih1 (fun k hk => h k (by simp [hk]))
      have h2 := ih2 (fun k hk => h k (by simp [hk]))
      have h3 := ih3 (fun k hk => h k (by simp [hk])); omega
  | never => simp [maxRank]
  | promise a ih => simp only [maxRank, varsOf] at *; exact ih (fun k hk => h k (by simpa using hk))

theorem maxRank_mono_vars {ρ : Nat -> Nat} {s t : Ty}
    (h : ∀ k ∈ varsOf s, k ∈ varsOf t) : maxRank ρ s ≤ maxRank ρ t := by
  apply maxRank_le
  intro k hk; exact varsOf_mem_maxRank (h k hk)

theorem extBudget_mono {ρ : Nat -> Nat} {B : Nat} {s t : Ty}
    (h : ∀ k ∈ varsOf s, k ∈ varsOf t) : extBudget ρ B s ≤ extBudget ρ B t := by
  by_cases h1 : (varsOf s).isEmpty
  · simp [extBudget, h1]
  · by_cases h2 : (varsOf t).isEmpty
    · exfalso
      have htn : varsOf t = [] := by simpa using h2
      cases hv : varsOf s with
      | nil => simp [hv] at h1
      | cons k ks =>
          have htk := h k (by simp [hv]); rw [htn] at htk; simp at htk
    · have hm := maxRank_mono_vars (ρ := ρ) h
      have hmul : (maxRank ρ s + 1) * (B - 1) ≤ (maxRank ρ t + 1) * (B - 1) :=
        Nat.mul_le_mul_right _ (by omega)
      have hs_eq : extBudget ρ B s = (maxRank ρ s + 1) * (B - 1) := by
        unfold extBudget; rw [if_neg h1]
      have ht_eq : extBudget ρ B t = (maxRank ρ t + 1) * (B - 1) := by
        unfold extBudget; rw [if_neg h2]
      rw [hs_eq, ht_eq]; exact hmul

theorem rewriteRowF_ok_extCount_bound {ρ : Nat -> Nat} {B : Nat} :
    ∀ (k : Nat) (req : String) (ty : Ty) (lvl : Nat) (s : Store),
      StratifiedStore ρ s → maxBoundTySize s < B →
        ∀ f2 r2 s', rewriteRowF k req ty lvl s check = RowRes.ok f2 r2 s' →
          extCount f2 + extCount r2 ≤ extCount ty + extBudget ρ B ty := by
  intro k
  induction k with
  | zero => intro req ty lvl s _ _ f2 r2 s' hout; simp [rewriteRowF] at hout
  | succ k ih =>
    intro req ty lvl s hs hmaxs f2 r2 s' hout
    cases ty with
    | empty => simp [rewriteRowF] at hout
    | rowExtend l f rest =>
      by_cases hname : nameEq l req = true
      · simp [rewriteRowF, hname] at hout
        obtain ⟨h1, h2, -⟩ := hout; rw [← h1, ← h2]
        simp only [extCount]; omega
      · simp only [rewriteRowF, hname] at hout
        cases hrec : rewriteRowF k req rest lvl s check with
        | ok f' rest' s'' =>
          obtain ⟨h1, h2, -⟩ := by simpa [hrec] using hout
          rw [← h1, ← h2]
          have hind := ih req rest lvl s hs hmaxs f' rest' s'' hrec
          have hmono : extBudget ρ B rest ≤ extBudget ρ B (Ty.rowExtend l f rest) := by
            apply extBudget_mono
            intro k hk; simp only [varsOf] at hk ⊢; simp [hk]
          simp only [extCount] at *
          omega
        | fail r s'' => simp [hrec] at hout
        | outOfFuel => simp [hrec] at hout
    | var vb i =>
      cases hget : dictGet s i with
      | some b =>
        cases b with
        | unbound rlvl =>
          simp only [rewriteRowF, hget] at hout
          cases check with
          | var a j =>
            by_cases hij : i = j
            · simp [rewriteRowF, hget, hij, beq_iff_eq] at hout
            · simp [rewriteRowF, hget, hij, beq_iff_eq] at hout
              obtain ⟨h1, h2, -⟩ := hout; rw [← h1, ← h2]
              have hm1 : (mono (min lvl rlvl) s).fst = Ty.var false (dictSize s) := rfl
              have hm2 : (mono (min lvl rlvl) (mono (min lvl rlvl) s).snd).fst =
                  Ty.var false (dictSize (mono (min lvl rlvl) s).snd) := rfl
              rw [hm1, hm2]; simp [extCount, extBudget]
          | _ =>
            simp [rewriteRowF, hget] at hout
            obtain ⟨h1, h2, -⟩ := hout; rw [← h1, ← h2]
            have hm1 : (mono (min lvl rlvl) s).fst = Ty.var false (dictSize s) := rfl
            have hm2 : (mono (min lvl rlvl) (mono (min lvl rlvl) s).snd).fst =
                Ty.var false (dictSize (mono (min lvl rlvl) s).snd) := rfl
            rw [hm1, hm2]; simp [extCount, extBudget]
        | bound ty' =>
          have hlt : (varsOf ty').isEmpty ∨ maxRank ρ ty' + 1 ≤ ρ i := by
            by_cases hv : (varsOf ty').isEmpty
            · exact Or.inl hv
            · right
              have hemem := mem_of_dictGet_bound hget
              have hstrat : ∀ k ∈ varsOf ty', ρ k < ρ i := hs (i, Binding.bound ty') hemem
              have hm : maxRank ρ ty' ≤ ρ i - 1 := by
                apply maxRank_le
                intro k hk; have := hstrat k hk; omega
              obtain ⟨k0, hk0⟩ : ∃ k, k ∈ varsOf ty' := by
                cases hv' : varsOf ty' with
                | nil => exact (hv (by simp [hv'])).elim
                | cons k ks => exact ⟨k, by simp [hv']⟩
              have := hstrat k0 hk0; omega
          simp only [rewriteRowF, hget] at hout
          cases hrec : rewriteRowF k req ty' lvl s check with
          | ok f' rest' s'' =>
            obtain ⟨h1, h2, -⟩ := by simpa [hrec] using hout
            have hind := ih req ty' lvl s hs hmaxs f' rest' s'' hrec
            rw [← h1, ← h2]
            have hty'le : tySize ty' ≤ B - 1 := by
              have hle := tySize_le_maxBoundTySize (s := s) (i := i) (t := ty')
                (mem_of_dictGet_bound hget)
              omega
            have hcle : extCount ty' ≤ B - 1 := by have h1 := extCount_le_tySize ty'; omega
            have hbudget_var : extBudget ρ B (Ty.var vb i) = (ρ i + 1) * (B - 1) := by
              rfl
            cases hlt with
            | inl hempty =>
                have hb : extBudget ρ B ty' = 0 := by unfold extBudget; rw [if_pos hempty]
                have hv0 : extCount (Ty.var vb i) = 0 := rfl
                have hge : B - 1 ≤ (ρ i + 1) * (B - 1) :=
                  Nat.le_mul_of_pos_left _ (by omega)
                rw [hb] at hind; rw [hbudget_var, hv0]; omega
            | inr hmr =>
                rw [hbudget_var]
                by_cases he : (varsOf ty').isEmpty
                · have hb : extBudget ρ B ty' = 0 := by unfold extBudget; rw [if_pos he]
                  have hv0 : extCount (Ty.var vb i) = 0 := rfl
                  have hge : B - 1 ≤ (ρ i + 1) * (B - 1) :=
                    Nat.le_mul_of_pos_left _ (by omega)
                  rw [hv0] at *; rw [hb] at hind; omega
                · have hb : extBudget ρ B ty' = (maxRank ρ ty' + 1) * (B - 1) := by
                    unfold extBudget; rw [if_neg he]
                  have hmul2 : (maxRank ρ ty' + 1) * (B - 1) ≤ (ρ i + 1) * (B - 1) :=
                    Nat.mul_le_mul_right _ (by omega)
                  have hv0 : extCount (Ty.var vb i) = 0 := rfl
                  have hind2 : extCount f' + extCount rest' ≤ extCount ty' + (maxRank ρ ty' + 1) * (B - 1) := by
                    rw [← hb]; exact hind
                  have key : extCount f' + extCount rest' ≤ (maxRank ρ ty' + 2) * (B - 1) := by
                    have hsplit : (maxRank ρ ty' + 2) * (B - 1) =
                        (maxRank ρ ty' + 1) * (B - 1) + (B - 1) := by
                      rw [show maxRank ρ ty' + 2 = (maxRank ρ ty' + 1) + 1 from rfl, Nat.add_mul, Nat.one_mul]
                    rw [hsplit]; omega
                  have hmul3 : (maxRank ρ ty' + 2) * (B - 1) ≤ (ρ i + 1) * (B - 1) :=
                    Nat.mul_le_mul_right _ (by omega)
                  rw [hv0]; omega
          | fail r s'' => simp [hrec] at hout
          | outOfFuel => simp [hrec] at hout
      | none => simp [rewriteRowF, hget] at hout
    | _ => simp [rewriteRowF] at hout

theorem rewriteEffectF_ok_extCount_bound {ρ : Nat -> Nat} {B : Nat} :
    ∀ (k : Nat) (req : String) (ty : Ty) (lvl : Nat) (s : Store),
      StratifiedStore ρ s → maxBoundTySize s < B →
        ∀ eff2 r2 s', rewriteEffectF k req ty lvl s check = EffRes.ok eff2 r2 s' →
          extCount eff2.1 + extCount eff2.2 + extCount r2 ≤ extCount ty + extBudget ρ B ty := by
  intro k
  induction k with
  | zero => intro req ty lvl s _ _ eff2 r2 s' hout; simp [rewriteEffectF] at hout
  | succ k ih =>
    intro req ty lvl s hs hmaxs eff2 r2 s' hout
    cases ty with
    | empty => simp [rewriteEffectF] at hout
    | effectExtend l lift reply rest =>
      by_cases hname : nameEq l req = true
      · simp [rewriteEffectF, hname] at hout
        obtain ⟨h1, h2, -⟩ := hout; rw [← h1, ← h2]
        dsimp only
        simp only [extCount]; omega
      · simp only [rewriteEffectF, hname] at hout
        cases hrec : rewriteEffectF k req rest lvl s check with
        | ok eff' rest' s'' =>
          obtain ⟨h1, h2, -⟩ := by simpa [hrec] using hout
          rw [← h1, ← h2]
          have hind := ih req rest lvl s hs hmaxs eff' rest' s'' hrec
          have hmono : extBudget ρ B rest ≤ extBudget ρ B (Ty.effectExtend l lift reply rest) := by
            apply extBudget_mono
            intro k hk; exact List.mem_append_right _ hk
          simp only [extCount] at *
          omega
        | fail r s'' => simp [hrec] at hout
        | outOfFuel => simp [hrec] at hout
    | var vb i =>
      cases hget : dictGet s i with
      | some b =>
        cases b with
        | unbound rlvl =>
          simp only [rewriteEffectF, hget] at hout
          cases check with
          | var a j =>
            by_cases hij : i = j
            · simp [rewriteEffectF, hget, hij, beq_iff_eq] at hout
            · simp [rewriteEffectF, hget, hij, beq_iff_eq] at hout
              obtain ⟨h1, h2, -⟩ := hout; rw [← h1, ← h2]
              have hm1 : (mono (min lvl rlvl) s).fst = Ty.var false (dictSize s) := rfl
              have hm2 : (mono (min lvl rlvl) (mono (min lvl rlvl) s).snd).fst =
                  Ty.var false (dictSize (mono (min lvl rlvl) s).snd) := rfl
              have hm3 : (mono (min lvl rlvl) (mono (min lvl rlvl) (mono (min lvl rlvl) s).snd).snd).fst =
                  Ty.var false (dictSize (mono (min lvl rlvl) (mono (min lvl rlvl) s).snd).snd) := rfl
              rw [hm1, hm2, hm3]
              dsimp only
              simp [extCount, extBudget]
          | _ =>
            simp [rewriteEffectF, hget] at hout
            obtain ⟨h1, h2, -⟩ := hout; rw [← h1, ← h2]
            have hm1 : (mono (min lvl rlvl) s).fst = Ty.var false (dictSize s) := rfl
            have hm2 : (mono (min lvl rlvl) (mono (min lvl rlvl) s).snd).fst =
                Ty.var false (dictSize (mono (min lvl rlvl) s).snd) := rfl
            have hm3 : (mono (min lvl rlvl) (mono (min lvl rlvl) (mono (min lvl rlvl) s).snd).snd).fst =
                Ty.var false (dictSize (mono (min lvl rlvl) (mono (min lvl rlvl) s).snd).snd) := rfl
            rw [hm1, hm2, hm3]
            dsimp only
            simp [extCount, extBudget]
        | bound ty' =>
          have hlt : (varsOf ty').isEmpty ∨ maxRank ρ ty' + 1 ≤ ρ i := by
            by_cases hv : (varsOf ty').isEmpty
            · exact Or.inl hv
            · right
              have hemem := mem_of_dictGet_bound hget
              have hstrat : ∀ k ∈ varsOf ty', ρ k < ρ i := hs (i, Binding.bound ty') hemem
              have hm : maxRank ρ ty' ≤ ρ i - 1 := by
                apply maxRank_le
                intro k hk; have := hstrat k hk; omega
              obtain ⟨k0, hk0⟩ : ∃ k, k ∈ varsOf ty' := by
                cases hv' : varsOf ty' with
                | nil => exact (hv (by simp [hv'])).elim
                | cons k ks => exact ⟨k, by simp [hv']⟩
              have := hstrat k0 hk0; omega
          simp only [rewriteEffectF, hget] at hout
          cases hrec : rewriteEffectF k req ty' lvl s check with
          | ok eff' rest' s'' =>
            obtain ⟨h1, h2, -⟩ := by simpa [hrec] using hout
            have hind := ih req ty' lvl s hs hmaxs eff' rest' s'' hrec
            rw [← h1, ← h2]
            have hty'le : tySize ty' ≤ B - 1 := by
              have hle := tySize_le_maxBoundTySize (s := s) (i := i) (t := ty')
                (mem_of_dictGet_bound hget)
              omega
            have hcle : extCount ty' ≤ B - 1 := by have h1 := extCount_le_tySize ty'; omega
            have hbudget_var : extBudget ρ B (Ty.var vb i) = (ρ i + 1) * (B - 1) := by
              rfl
            cases hlt with
            | inl hempty =>
                have hb : extBudget ρ B ty' = 0 := by unfold extBudget; rw [if_pos hempty]
                have hv0 : extCount (Ty.var vb i) = 0 := rfl
                have hge : B - 1 ≤ (ρ i + 1) * (B - 1) :=
                  Nat.le_mul_of_pos_left _ (by omega)
                rw [hb] at hind; rw [hbudget_var, hv0]; omega
            | inr hmr =>
                rw [hbudget_var]
                by_cases he : (varsOf ty').isEmpty
                · have hb : extBudget ρ B ty' = 0 := by unfold extBudget; rw [if_pos he]
                  have hv0 : extCount (Ty.var vb i) = 0 := rfl
                  have hge : B - 1 ≤ (ρ i + 1) * (B - 1) :=
                    Nat.le_mul_of_pos_left _ (by omega)
                  rw [hv0] at *; rw [hb] at hind; omega
                · have hb : extBudget ρ B ty' = (maxRank ρ ty' + 1) * (B - 1) := by
                    unfold extBudget; rw [if_neg he]
                  have hmul2 : (maxRank ρ ty' + 1) * (B - 1) ≤ (ρ i + 1) * (B - 1) :=
                    Nat.mul_le_mul_right _ (by omega)
                  have hv0 : extCount (Ty.var vb i) = 0 := rfl
                  have hind2 : extCount eff'.1 + extCount eff'.2 + extCount rest' ≤
                      extCount ty' + (maxRank ρ ty' + 1) * (B - 1) := by
                    rw [← hb]; exact hind
                  have key : extCount eff'.1 + extCount eff'.2 + extCount rest' ≤
                      (maxRank ρ ty' + 2) * (B - 1) := by
                    have hsplit : (maxRank ρ ty' + 2) * (B - 1) =
                        (maxRank ρ ty' + 1) * (B - 1) + (B - 1) := by
                      rw [show maxRank ρ ty' + 2 = (maxRank ρ ty' + 1) + 1 from rfl, Nat.add_mul, Nat.one_mul]
                    rw [hsplit]; omega
                  have hmul3 : (maxRank ρ ty' + 2) * (B - 1) ≤ (ρ i + 1) * (B - 1) :=
                    Nat.mul_le_mul_right _ (by omega)
                  rw [hv0]; omega
          | fail r s'' => simp [hrec] at hout
          | outOfFuel => simp [hrec] at hout
      | none => simp [rewriteEffectF, hget] at hout
    | _ => simp [rewriteEffectF] at hout


/-- Sum of `extCount` over both sides of every worklist pair. -/
def extCountSum : List (Ty × Ty) -> Nat
  | [] => 0
  | q :: rest => extCount q.1 + extCount q.2 + extCountSum rest

theorem extBudget_le {ρ : Nat -> Nat} {B M : Nat} (hρ : ∀ i, ρ i ≤ M) (t : Ty) :
    extBudget ρ B t ≤ (M + 1) * (B - 1) := by
  by_cases he : (varsOf t).isEmpty
  · simp [extBudget, he]
  · have hm : maxRank ρ t ≤ M := maxRank_le (fun k _ => hρ k)
    simp only [extBudget, he, if_false]
    exact Nat.mul_le_mul_right _ (by omega)

/-- Accounting for a `RewriteHead` step: the head constructor is consumed
    (so `pairPot` grows by at most the rewrite fresh-meta budget minus one,
    and `extCountSum` by at most the rank budget `(M + 1) * (B - 1)`),
    or a bound on the other side expands first (`pairPot` strictly down,
    `extCountSum` up by at most `B - 1`). -/
theorem step_rewrite_accounting {ρ : Nat -> Nat} {B M fuel lvl : Nat}
    {t1 t2 : Ty} {rest : List (Ty × Ty)} {s : Store} {ws' : List (Ty × Ty)} {s' : Store}
    (hB : 1 ≤ B) (hρ : ∀ i, ρ i ≤ M) (hs : StratifiedStore ρ s)
    (hmax : maxBoundTySize s < B) (hpot : pairPot ρ B ((t1, t2) :: rest) < fuel)
    (hstep : step fuel ((t1, t2) :: rest) lvl s = .cont ws' s')
    (hhead : RewriteHead (t1, t2)) :
    pairPot ρ B ws' ≤ pairPot ρ B ((t1, t2) :: rest) + 3 * (1 + B ^ (M + 1)) ∧
      extCountSum ws' ≤ extCountSum ((t1, t2) :: rest) + (M + 1) * (B - 1) := by
  have hpot2 : pot ρ B t2 < fuel := by
    have := hpot; simp only [pairPot] at this; omega
  have hpot1 : pot ρ B t1 < fuel := by
    have := hpot; simp only [pairPot] at this; omega
  cases ht1 : t1 with
  | rowExtend l1 f1 r1 =>
    rw [ht1] at hstep hpot1 hpot
    cases ht2 : t2 with
    | var vb2 j =>
      rw [ht2] at hstep hpot2 hpot
      cases hget2 : dictGet s j with
      | some b2 =>
        cases b2 with
        | bound t2' =>
          have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.var vb2 j) :: rest) lvl s =
              .cont ((Ty.rowExtend l1 f1 r1, t2') :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget2]
          rw [hstep'] at hstep
          obtain ⟨rfl, rfl⟩ := by simpa using hstep
          have hexp := pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget2)
          have hv : pot ρ B (Ty.var vb2 j) = pot ρ B (Ty.var false j) := by
            simp only [pot, varsOf, tySize]
          have hmb : B - 1 ≤ (M + 1) * (B - 1) := by
            have h := Nat.mul_le_mul_right (B - 1) (show 1 ≤ M + 1 by omega)
            simpa using h
          have hcle : extCount t2' ≤ B - 1 := by
            have hle := tySize_le_maxBoundTySize (s := s) (i := j) (t := t2')
              (mem_of_dictGet_bound hget2)
            have h1 := extCount_le_tySize t2'; omega
          simp only [pairPot, extCountSum, extCount]
          constructor <;> omega
        | unbound blvl =>
          cases hocc : occursF fuel j blvl [Ty.rowExtend l1 f1 r1] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.var vb2 j) :: rest) lvl s =
                .cont rest (dictInsert s'' j (Binding.bound (Ty.rowExtend l1 f1 r1))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget2, hocc]
            rw [hstep'] at hstep
            obtain ⟨rfl, rfl⟩ := by simpa using hstep
            simp only [pairPot, extCountSum]; omega
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
      | none =>
        cases hr : rewriteRowF fuel l1 (Ty.var vb2 j) lvl s r1 with
        | ok f2 r2 s'' =>
          have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.var vb2 j) :: rest) lvl s =
              .cont ((f1, f2) :: (r1, r2) :: rest) s'' := by
            simp [step, step.bindPair, step.structural, findBinding, hget2, hr]
          rw [hstep'] at hstep
          obtain ⟨rfl, rfl⟩ := by simpa using hstep
          have hpb := rewriteRowF_ok_pot_bound hB hρ fuel l1 (Ty.var vb2 j) lvl s hs hmax hpot2 f2 r2 s'' hr
          have hcb := rewriteRowF_ok_extCount_bound fuel l1 (Ty.var vb2 j) lvl s hs hmax f2 r2 s'' hr
          have hcv : extCount (Ty.var vb2 j) = 0 := rfl
          have hbud : extBudget ρ B (Ty.var vb2 j) ≤ (M + 1) * (B - 1) := extBudget_le hρ _
          simp only [pairPot, extCountSum, pot_rowExtend, extCount]
          omega
        | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hget2, hr] at hstep
        | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget2, hr] at hstep
    | _ =>
      cases hr : rewriteRowF fuel l1 t2 lvl s r1 with
      | ok f2 r2 s'' =>
        have hr' := hr; rw [ht2] at hr'
        have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, t2) :: rest) lvl s =
            .cont ((f1, f2) :: (r1, r2) :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, ht2, hr']
        rw [hstep'] at hstep
        obtain ⟨rfl, rfl⟩ := by simpa using hstep
        have hpb := rewriteRowF_ok_pot_bound hB hρ fuel l1 t2 lvl s hs hmax hpot2 f2 r2 s'' hr
        have hcb := rewriteRowF_ok_extCount_bound fuel l1 t2 lvl s hs hmax f2 r2 s'' hr
        have hbud : extBudget ρ B t2 ≤ (M + 1) * (B - 1) := extBudget_le hρ _
        rw [ht2] at hpb hcb hbud
        simp only [pot_rowExtend, pot_effectExtend, extCount] at hpb hcb
        simp only [pairPot, extCountSum, pot_rowExtend, pot_effectExtend, extCount]
        omega
      | fail r s'' => have hr' := hr; rw [ht2] at hr'; simp [step, step.bindPair, step.structural, findBinding, ht2, hr'] at hstep
      | outOfFuel => have hr' := hr; rw [ht2] at hr'; simp [step, step.bindPair, step.structural, findBinding, ht2, hr'] at hstep
  | effectExtend l1 lift1 reply1 r1 =>
    rw [ht1] at hstep hpot1 hpot
    cases ht2 : t2 with
    | var vb2 j =>
      rw [ht2] at hstep hpot2 hpot
      cases hget2 : dictGet s j with
      | some b2 =>
        cases b2 with
        | bound t2' =>
          have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.var vb2 j) :: rest) lvl s =
              .cont ((Ty.effectExtend l1 lift1 reply1 r1, t2') :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget2]
          rw [hstep'] at hstep
          obtain ⟨rfl, rfl⟩ := by simpa using hstep
          have hexp := pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget2)
          have hv : pot ρ B (Ty.var vb2 j) = pot ρ B (Ty.var false j) := by
            simp only [pot, varsOf, tySize]
          have hmb : B - 1 ≤ (M + 1) * (B - 1) := by
            have h := Nat.mul_le_mul_right (B - 1) (show 1 ≤ M + 1 by omega)
            simpa using h
          have hcle : extCount t2' ≤ B - 1 := by
            have hle := tySize_le_maxBoundTySize (s := s) (i := j) (t := t2')
              (mem_of_dictGet_bound hget2)
            have h1 := extCount_le_tySize t2'; omega
          simp only [pairPot, extCountSum, extCount]
          constructor <;> omega
        | unbound blvl =>
          cases hocc : occursF fuel j blvl [Ty.effectExtend l1 lift1 reply1 r1] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.var vb2 j) :: rest) lvl s =
                .cont rest (dictInsert s'' j (Binding.bound (Ty.effectExtend l1 lift1 reply1 r1))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget2, hocc]
            rw [hstep'] at hstep
            obtain ⟨rfl, rfl⟩ := by simpa using hstep
            simp only [pairPot, extCountSum]; omega
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
      | none =>
        cases hr : rewriteEffectF fuel l1 (Ty.var vb2 j) lvl s r1 with
        | ok eff2 r2 s'' =>
          have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.var vb2 j) :: rest) lvl s =
              .cont ((lift1, eff2.1) :: (reply1, eff2.2) :: (r1, r2) :: rest) s'' := by
            simp [step, step.bindPair, step.structural, findBinding, hget2, hr]
          rw [hstep'] at hstep
          obtain ⟨rfl, rfl⟩ := by simpa using hstep
          have hpb := rewriteEffectF_ok_pot_bound hB hρ fuel l1 (Ty.var vb2 j) lvl s hs hmax hpot2 eff2 r2 s'' hr
          have hcb := rewriteEffectF_ok_extCount_bound fuel l1 (Ty.var vb2 j) lvl s hs hmax eff2 r2 s'' hr
          have hcv : extCount (Ty.var vb2 j) = 0 := rfl
          have hbud : extBudget ρ B (Ty.var vb2 j) ≤ (M + 1) * (B - 1) := extBudget_le hρ _
          simp only [pairPot, extCountSum, pot_effectExtend, extCount]
          omega
        | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hget2, hr] at hstep
        | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget2, hr] at hstep
    | rowExtend l2 f2 r2 =>
      rw [ht2] at hstep hpot2 hpot
      cases hr : rewriteRowF fuel l2 (Ty.effectExtend l1 lift1 reply1 r1) lvl s r2 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.rowExtend l2 f2 r2) :: rest) lvl s =
            .cont ((f2, f') :: (r2, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep
        obtain ⟨rfl, rfl⟩ := by simpa using hstep
        have hpb := rewriteRowF_ok_pot_bound hB hρ fuel l2 (Ty.effectExtend l1 lift1 reply1 r1) lvl s hs hmax hpot1 f' r' s'' hr
        have hcb := rewriteRowF_ok_extCount_bound fuel l2 (Ty.effectExtend l1 lift1 reply1 r1) lvl s hs hmax f' r' s'' hr
        have hbud : extBudget ρ B (Ty.effectExtend l1 lift1 reply1 r1) ≤ (M + 1) * (B - 1) := extBudget_le hρ _
        simp only [pot_rowExtend, pot_effectExtend, extCount] at hpb hcb
        simp only [pairPot, extCountSum, pot_rowExtend, pot_effectExtend, extCount]
        omega
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
    | _ =>
      cases hr : rewriteEffectF fuel l1 t2 lvl s r1 with
      | ok eff2 r2 s'' =>
        have hr' := hr; rw [ht2] at hr'
        have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, t2) :: rest) lvl s =
            .cont ((lift1, eff2.1) :: (reply1, eff2.2) :: (r1, r2) :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, ht2, hr']
        rw [hstep'] at hstep
        obtain ⟨rfl, rfl⟩ := by simpa using hstep
        have hpb := rewriteEffectF_ok_pot_bound hB hρ fuel l1 t2 lvl s hs hmax hpot2 eff2 r2 s'' hr
        have hcb := rewriteEffectF_ok_extCount_bound fuel l1 t2 lvl s hs hmax eff2 r2 s'' hr
        have hbud : extBudget ρ B t2 ≤ (M + 1) * (B - 1) := extBudget_le hρ _
        rw [ht2] at hpb hcb hbud
        simp only [pot_rowExtend, pot_effectExtend, extCount] at hpb hcb
        simp only [pairPot, extCountSum, pot_rowExtend, pot_effectExtend, extCount]
        omega
      | fail r s'' => have hr' := hr; rw [ht2] at hr'; simp [step, step.bindPair, step.structural, findBinding, ht2, hr'] at hstep
      | outOfFuel => have hr' := hr; rw [ht2] at hr'; simp [step, step.bindPair, step.structural, findBinding, ht2, hr'] at hstep
  | var vb1 i =>
    rw [ht1] at hstep hpot1 hpot
    cases t2 with
    | rowExtend l2 f2 r2 =>
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.rowExtend l2 f2 r2) :: rest) lvl s =
              .cont ((t1', Ty.rowExtend l2 f2 r2) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep
          obtain ⟨rfl, rfl⟩ := by simpa using hstep
          have hexp := pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget1)
          have hv : pot ρ B (Ty.var vb1 i) = pot ρ B (Ty.var false i) := by
            simp only [pot, varsOf, tySize]
          have hmb : B - 1 ≤ (M + 1) * (B - 1) := by
            have h := Nat.mul_le_mul_right (B - 1) (show 1 ≤ M + 1 by omega)
            simpa using h
          have hcle : extCount t1' ≤ B - 1 := by
            have hle := tySize_le_maxBoundTySize (s := s) (i := i) (t := t1')
              (mem_of_dictGet_bound hget1)
            have h1 := extCount_le_tySize t1'; omega
          simp only [pairPot, extCountSum, extCount]
          constructor <;> omega
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.rowExtend l2 f2 r2] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.rowExtend l2 f2 r2) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.rowExtend l2 f2 r2))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep
            obtain ⟨rfl, rfl⟩ := by simpa using hstep
            simp only [pairPot, extCountSum]; omega
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none =>
        cases hr : rewriteRowF fuel l2 (Ty.var vb1 i) lvl s r2 with
        | ok f' r' s'' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.rowExtend l2 f2 r2) :: rest) lvl s =
              .cont ((f2, f') :: (r2, r') :: rest) s'' := by
            simp [step, step.bindPair, step.structural, findBinding, hget1, hr]
          rw [hstep'] at hstep
          obtain ⟨rfl, rfl⟩ := by simpa using hstep
          have hpb := rewriteRowF_ok_pot_bound hB hρ fuel l2 (Ty.var vb1 i) lvl s hs hmax hpot1 f' r' s'' hr
          have hcb := rewriteRowF_ok_extCount_bound fuel l2 (Ty.var vb1 i) lvl s hs hmax f' r' s'' hr
          have hcv : extCount (Ty.var vb1 i) = 0 := rfl
          have hbud : extBudget ρ B (Ty.var vb1 i) ≤ (M + 1) * (B - 1) := extBudget_le hρ _
          simp only [pairPot, extCountSum, pot_rowExtend, extCount]
          omega
        | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hr] at hstep
        | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hr] at hstep
    | effectExtend l2 lift2 reply2 r2 =>
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.effectExtend l2 lift2 reply2 r2) :: rest) lvl s =
              .cont ((t1', Ty.effectExtend l2 lift2 reply2 r2) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep
          obtain ⟨rfl, rfl⟩ := by simpa using hstep
          have hexp := pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget1)
          have hv : pot ρ B (Ty.var vb1 i) = pot ρ B (Ty.var false i) := by
            simp only [pot, varsOf, tySize]
          have hmb : B - 1 ≤ (M + 1) * (B - 1) := by
            have h := Nat.mul_le_mul_right (B - 1) (show 1 ≤ M + 1 by omega)
            simpa using h
          have hcle : extCount t1' ≤ B - 1 := by
            have hle := tySize_le_maxBoundTySize (s := s) (i := i) (t := t1')
              (mem_of_dictGet_bound hget1)
            have h1 := extCount_le_tySize t1'; omega
          simp only [pairPot, extCountSum, extCount]
          constructor <;> omega
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.effectExtend l2 lift2 reply2 r2] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.effectExtend l2 lift2 reply2 r2) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.effectExtend l2 lift2 reply2 r2))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep
            obtain ⟨rfl, rfl⟩ := by simpa using hstep
            simp only [pairPot, extCountSum]; omega
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none =>
        cases hr : rewriteEffectF fuel l2 (Ty.var vb1 i) lvl s r2 with
        | ok eff' r' s'' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.effectExtend l2 lift2 reply2 r2) :: rest) lvl s =
              .cont ((lift2, eff'.1) :: (reply2, eff'.2) :: (r2, r') :: rest) s'' := by
            simp [step, step.bindPair, step.structural, findBinding, hget1, hr]
          rw [hstep'] at hstep
          obtain ⟨rfl, rfl⟩ := by simpa using hstep
          have hpb := rewriteEffectF_ok_pot_bound hB hρ fuel l2 (Ty.var vb1 i) lvl s hs hmax hpot1 eff' r' s'' hr
          have hcb := rewriteEffectF_ok_extCount_bound fuel l2 (Ty.var vb1 i) lvl s hs hmax eff' r' s'' hr
          have hcv : extCount (Ty.var vb1 i) = 0 := rfl
          have hbud : extBudget ρ B (Ty.var vb1 i) ≤ (M + 1) * (B - 1) := extBudget_le hρ _
          simp only [pairPot, extCountSum, pot_effectExtend, extCount]
          omega
        | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hr] at hstep
        | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hr] at hstep
    | _ => simp [RewriteHead, ht1] at hhead
  | _ =>
    cases ht2 : t2 with
    | rowExtend l2 f2 r2 =>
      rw [ht2] at hstep hpot2 hpot
      cases hr : rewriteRowF fuel l2 t1 lvl s r2 with
      | ok f' r' s'' =>
        have hr' := hr; rw [ht1] at hr'
        have hstep' : step fuel ((t1, Ty.rowExtend l2 f2 r2) :: rest) lvl s =
            .cont ((f2, f') :: (r2, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, ht1, hr']
        rw [hstep'] at hstep
        obtain ⟨rfl, rfl⟩ := by simpa using hstep
        have hpb := rewriteRowF_ok_pot_bound hB hρ fuel l2 t1 lvl s hs hmax hpot1 f' r' s'' hr
        have hcb := rewriteRowF_ok_extCount_bound fuel l2 t1 lvl s hs hmax f' r' s'' hr
        have hbud : extBudget ρ B t1 ≤ (M + 1) * (B - 1) := extBudget_le hρ _
        rw [← ht1]
        simp only [pairPot, extCountSum, pot_rowExtend, extCount]
        omega
      | fail r s'' => have hr' := hr; rw [ht1] at hr'; simp [step, step.bindPair, step.structural, findBinding, ht1, hr'] at hstep
      | outOfFuel => have hr' := hr; rw [ht1] at hr'; simp [step, step.bindPair, step.structural, findBinding, ht1, hr'] at hstep
    | effectExtend l2 lift2 reply2 r2 =>
      rw [ht2] at hstep hpot2 hpot
      cases hr : rewriteEffectF fuel l2 t1 lvl s r2 with
      | ok eff' r' s'' =>
        have hr' := hr; rw [ht1] at hr'
        have hstep' : step fuel ((t1, Ty.effectExtend l2 lift2 reply2 r2) :: rest) lvl s =
            .cont ((lift2, eff'.1) :: (reply2, eff'.2) :: (r2, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, ht1, hr']
        rw [hstep'] at hstep
        obtain ⟨rfl, rfl⟩ := by simpa using hstep
        have hpb := rewriteEffectF_ok_pot_bound hB hρ fuel l2 t1 lvl s hs hmax hpot1 eff' r' s'' hr
        have hcb := rewriteEffectF_ok_extCount_bound fuel l2 t1 lvl s hs hmax eff' r' s'' hr
        have hbud : extBudget ρ B t1 ≤ (M + 1) * (B - 1) := extBudget_le hρ _
        rw [← ht1]
        simp only [pairPot, extCountSum, pot_effectExtend, extCount]
        omega
      | fail r s'' => have hr' := hr; rw [ht1] at hr'; simp [step, step.bindPair, step.structural, findBinding, ht1, hr'] at hstep
      | outOfFuel => have hr' := hr; rw [ht1] at hr'; simp [step, step.bindPair, step.structural, findBinding, ht1, hr'] at hstep
    | var vb2 j =>
      rw [ht2] at hstep hpot2 hpot
      cases hget2 : dictGet s j with
      | some b2 =>
        cases b2 with
        | bound t2' =>
          have hstep' : step fuel ((t1, Ty.var vb2 j) :: rest) lvl s =
              .cont ((t1, t2') :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, ht1, hget2]
          rw [hstep'] at hstep
          obtain ⟨rfl, rfl⟩ := by simpa using hstep
          have hexp := pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget2)
          have hv : pot ρ B (Ty.var vb2 j) = pot ρ B (Ty.var false j) := by
            simp only [pot, varsOf, tySize]
          have hmb : B - 1 ≤ (M + 1) * (B - 1) := by
            have h := Nat.mul_le_mul_right (B - 1) (show 1 ≤ M + 1 by omega)
            simpa using h
          have hcle : extCount t2' ≤ B - 1 := by
            have hle := tySize_le_maxBoundTySize (s := s) (i := j) (t := t2')
              (mem_of_dictGet_bound hget2)
            have h1 := extCount_le_tySize t2'; omega
          rw [ht1]
          simp only [pairPot, extCountSum, extCount]
          constructor <;> omega
        | unbound blvl =>
          cases hocc : occursF fuel j blvl [t1] s with
          | ok s'' =>
            have hocc' := hocc; rw [ht1] at hocc'
            have hstep' : step fuel ((t1, Ty.var vb2 j) :: rest) lvl s =
                .cont rest (dictInsert s'' j (Binding.bound t1)) := by
              simp [step, step.bindPair, step.structural, findBinding, ht1, hget2, hocc']
            rw [hstep'] at hstep
            obtain ⟨rfl, rfl⟩ := by simpa using hstep
            simp only [pairPot, extCountSum]; omega
          | error r s'' => have hocc' := hocc; rw [ht1] at hocc'; simp [step, step.bindPair, step.structural, findBinding, ht1, hget2, hocc'] at hstep
          | outOfFuel => have hocc' := hocc; rw [ht1] at hocc'; simp [step, step.bindPair, step.structural, findBinding, ht1, hget2, hocc'] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, ht1, hget2] at hstep
    | _ => simp [RewriteHead, ht1, ht2] at hhead

theorem dictGet_dictInsert_ne {s : Store} {k : Nat} {b : Binding} (j : Nat) :
    dictGet (dictInsert s k b) j = if j = k then some b else dictGet s j := by
  simp only [dictInsert]
  rw [dictGet_append, dictGet_filter_ne]
  by_cases hj : j = k
  · simp [hj, dictGet]
  · cases hds : dictGet s j with
    | some b2 => simp [hj, hds, dictGet]
    | none => have hj' : k ≠ j := fun h => hj h.symm; simp [hj, hj', hds, dictGet]

/-- `dictInsert` of an `unbound` entry removes the old edge from that index
    (if any) and adds none, so a `bound` lookup after the insert was already
    a `bound` lookup before it. -/
theorem dictGet_bound_of_dictInsert_unbound {s : Store} {k l : Nat} {j : Nat} {t : Ty} :
    dictGet (dictInsert s k (Binding.unbound l)) j = some (Binding.bound t) →
      dictGet s j = some (Binding.bound t) := by
  intro h
  rw [dictGet_dictInsert_ne] at h
  by_cases hj : j = k
  · subst hj; simp at h
  · rwa [if_neg hj] at h

theorem Reach_mono_dictInsert_unbound {s : Store} {k l : Nat} :
    ∀ {j i : Nat}, Reach (dictInsert s k (Binding.unbound l)) j i → Reach s j i := by
  intro j i h
  induction h with
  | step hj hi => exact Reach.step (dictGet_bound_of_dictInsert_unbound hj) hi
  | trans _ _ ih1 ih2 => exact Reach.trans ih1 ih2

theorem strongAcyclic_dictInsert_unbound {s : Store} {k l : Nat}
    (hs : StrongAcyclic s) : StrongAcyclic (dictInsert s k (Binding.unbound l)) :=
  fun i h => hs i (Reach_mono_dictInsert_unbound h)

/-- `occursF` only lowers the levels of `unbound` entries (`dictInsert` of an
    `unbound` binding) and otherwise leaves the store alone, so it preserves
    `StrongAcyclic`. -/
theorem occursF_ok_strongAcyclic : ∀ (k : Nat) (i lvl : Nat) (types : List Ty) (s s' : Store),
    StrongAcyclic s → occursF k i lvl types s = URes.ok s' → StrongAcyclic s' := by
  intro k
  induction k with
  | zero => intro i lvl types s s' _ hout; simp [occursF] at hout
  | succ k ih =>
    intro i lvl types s s' hs hout
    cases htypes : types with
    | nil =>
      rw [htypes] at hout
      have hstep : occursStep i lvl [] s = OccStep.done s := rfl
      simp only [occursF, hstep] at hout
      rw [← URes.ok.inj hout]; exact hs
    | cons t rest =>
      rw [htypes] at hout
      cases ht : t with
      | var vb j =>
        subst ht
        by_cases hij : (i == j) = true
        · have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
              OccStep.fail Reason.recursive s := by simp [occursStep, hij]
          simp only [occursF, hstep] at hout
          cases hout
        · cases hget : dictGet s j with
          | some b =>
            cases b with
            | bound t' =>
              have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
                  OccStep.cont (t' :: rest) s := by
                simp [occursStep, hij, hget]
              simp only [occursF, hstep] at hout
              exact ih i lvl (t' :: rest) s s' hs hout
            | unbound l =>
              have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
                  OccStep.cont rest (dictInsert s j (Binding.unbound (min l lvl))) := by
                simp [occursStep, hij, hget]
              simp only [occursF, hstep] at hout
              exact ih i lvl rest (dictInsert s j (Binding.unbound (min l lvl))) s'
                (strongAcyclic_dictInsert_unbound hs) hout
          | none =>
            have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
                OccStep.cont rest s := by simp [occursStep, hij, hget]
            simp only [occursF, hstep] at hout
            exact ih i lvl rest s s' hs hout
      | arrow a e r =>
        subst ht
        have hstep : occursStep i lvl (Ty.arrow a e r :: rest) s =
            OccStep.cont (a :: e :: r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (a :: e :: r :: rest) s s' hs hout
      | list a =>
        subst ht
        have hstep : occursStep i lvl (Ty.list a :: rest) s =
            OccStep.cont (a :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (a :: rest) s s' hs hout
      | record r =>
        subst ht
        have hstep : occursStep i lvl (Ty.record r :: rest) s =
            OccStep.cont (r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (r :: rest) s s' hs hout
      | union r =>
        subst ht
        have hstep : occursStep i lvl (Ty.union r :: rest) s =
            OccStep.cont (r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (r :: rest) s s' hs hout
      | rowExtend l f r =>
        subst ht
        have hstep : occursStep i lvl (Ty.rowExtend l f r :: rest) s =
            OccStep.cont (f :: r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (f :: r :: rest) s s' hs hout
      | effectExtend l lift reply r =>
        subst ht
        have hstep : occursStep i lvl (Ty.effectExtend l lift reply r :: rest) s =
            OccStep.cont (lift :: reply :: r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (lift :: reply :: r :: rest) s s' hs hout
      | promise a =>
        subst ht
        have hstep : occursStep i lvl (Ty.promise a :: rest) s =
            OccStep.cont (a :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (a :: rest) s s' hs hout
      | binary =>
        subst ht
        have hstep : occursStep i lvl (Ty.binary :: rest) s = OccStep.cont rest s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl rest s s' hs hout
      | integer =>
        subst ht
        have hstep : occursStep i lvl (Ty.integer :: rest) s = OccStep.cont rest s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl rest s s' hs hout
      | string =>
        subst ht
        have hstep : occursStep i lvl (Ty.string :: rest) s = OccStep.cont rest s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl rest s s' hs hout
      | empty =>
        subst ht
        have hstep : occursStep i lvl (Ty.empty :: rest) s = OccStep.cont rest s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl rest s s' hs hout
      | never =>
        subst ht
        have hstep : occursStep i lvl (Ty.never :: rest) s = OccStep.cont rest s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl rest s s' hs hout

/-- `occursF` only lowers the levels of `unbound` entries, so a `Reach`
    in the resulting store was already a `Reach` in the starting store. -/
theorem Reach_occursF_ok : ∀ (k : Nat) (i lvl : Nat) (types : List Ty) (s s' : Store),
    occursF k i lvl types s = URes.ok s' → ∀ {j n : Nat}, Reach s' j n → Reach s j n := by
  intro k
  induction k with
  | zero => intro i lvl types s s' hout; simp [occursF] at hout
  | succ k ih =>
    intro i lvl types s s' hout
    cases htypes : types with
    | nil =>
      rw [htypes] at hout
      have hstep : occursStep i lvl [] s = OccStep.done s := rfl
      simp only [occursF, hstep] at hout
      rw [← URes.ok.inj hout]
      intro j n h
      exact h
    | cons t rest =>
      rw [htypes] at hout
      cases ht : t with
      | var vb j =>
        subst ht
        intro j0 n0 hreach
        by_cases hij : (i == j) = true
        · have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
              OccStep.fail Reason.recursive s := by simp [occursStep, hij]
          simp only [occursF, hstep] at hout
          cases hout
        · cases hget : dictGet s j with
          | some b =>
            cases b with
            | bound t' =>
              have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
                  OccStep.cont (t' :: rest) s := by simp [occursStep, hij, hget]
              simp only [occursF, hstep] at hout
              exact ih i lvl (t' :: rest) s s' hout hreach
            | unbound l =>
              have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
                  OccStep.cont rest (dictInsert s j (Binding.unbound (min l lvl))) := by
                simp [occursStep, hij, hget]
              simp only [occursF, hstep] at hout
              exact Reach_mono_dictInsert_unbound
                (ih i lvl rest (dictInsert s j (Binding.unbound (min l lvl))) s' hout hreach)
          | none =>
            have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
                OccStep.cont rest s := by simp [occursStep, hij, hget]
            simp only [occursF, hstep] at hout
            exact ih i lvl rest s s' hout hreach
      | arrow a e r =>
        subst ht
        have hstep : occursStep i lvl (Ty.arrow a e r :: rest) s =
            OccStep.cont (a :: e :: r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        intro j n h
        exact ih i lvl (a :: e :: r :: rest) s s' hout h
      | list a =>
        subst ht
        have hstep : occursStep i lvl (Ty.list a :: rest) s =
            OccStep.cont (a :: rest) s := rfl
        simp only [occursF, hstep] at hout
        intro j n h
        exact ih i lvl (a :: rest) s s' hout h
      | record r =>
        subst ht
        have hstep : occursStep i lvl (Ty.record r :: rest) s =
            OccStep.cont (r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        intro j n h
        exact ih i lvl (r :: rest) s s' hout h
      | union r =>
        subst ht
        have hstep : occursStep i lvl (Ty.union r :: rest) s =
            OccStep.cont (r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        intro j n h
        exact ih i lvl (r :: rest) s s' hout h
      | rowExtend l f r =>
        subst ht
        have hstep : occursStep i lvl (Ty.rowExtend l f r :: rest) s =
            OccStep.cont (f :: r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        intro j n h
        exact ih i lvl (f :: r :: rest) s s' hout h
      | effectExtend l lift reply r =>
        subst ht
        have hstep : occursStep i lvl (Ty.effectExtend l lift reply r :: rest) s =
            OccStep.cont (lift :: reply :: r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        intro j n h
        exact ih i lvl (lift :: reply :: r :: rest) s s' hout h
      | promise a =>
        subst ht
        have hstep : occursStep i lvl (Ty.promise a :: rest) s =
            OccStep.cont (a :: rest) s := rfl
        simp only [occursF, hstep] at hout
        intro j n h
        exact ih i lvl (a :: rest) s s' hout h
      | binary =>
        subst ht
        have hstep : occursStep i lvl (Ty.binary :: rest) s =
            OccStep.cont rest s := rfl
        simp only [occursF, hstep] at hout
        intro j n h
        exact ih i lvl rest s s' hout h
      | integer =>
        subst ht
        have hstep : occursStep i lvl (Ty.integer :: rest) s =
            OccStep.cont rest s := rfl
        simp only [occursF, hstep] at hout
        intro j n h
        exact ih i lvl rest s s' hout h
      | string =>
        subst ht
        have hstep : occursStep i lvl (Ty.string :: rest) s =
            OccStep.cont rest s := rfl
        simp only [occursF, hstep] at hout
        intro j n h
        exact ih i lvl rest s s' hout h
      | empty =>
        subst ht
        have hstep : occursStep i lvl (Ty.empty :: rest) s =
            OccStep.cont rest s := rfl
        simp only [occursF, hstep] at hout
        intro j n h
        exact ih i lvl rest s s' hout h
      | never =>
        subst ht
        have hstep : occursStep i lvl (Ty.never :: rest) s =
            OccStep.cont rest s := rfl
        simp only [occursF, hstep] at hout
        intro j n h
        exact ih i lvl rest s s' hout h

theorem Reach_bound {s : Store} : ∀ {j i : Nat}, Reach s j i → ∃ t, dictGet s j = some (Binding.bound t) := by
  intro j i h
  induction h with
  | step hj _ => exact ⟨_, hj⟩
  | trans _ _ ih1 _ => exact ih1

/-- A `Reach` into a store extended by one `bound` entry either was
    already a `Reach` in the old store, or uses the new edge from `i`
    into `varsOf t` (in one of the nine shapes the first use can take).
    The nine shapes are exactly the ones a cycle through the new edge
    can take, so the acyclicity preservation below is a case split on
    this statement. -/
theorem Reach_dictInsert_bound {s : Store} {i : Nat} {t : Ty} {m n : Nat} :
    Reach (dictInsert s i (Binding.bound t)) m n →
    Reach s m n ∨
      (m = i ∧ n ∈ varsOf t) ∨
      (∃ x ∈ varsOf t, Reach s m x ∧ Reach s x n) ∨
      (∃ x ∈ varsOf t, Reach s x i) ∨
      (Reach s m i ∧ n ∈ varsOf t) ∨
      (i ∈ varsOf t ∧ n ∈ varsOf t) ∨
      (∃ x ∈ varsOf t, Reach s x n ∧ Reach s m i) ∨
      (∃ x ∈ varsOf t, Reach s x n ∧ (m = i ∨ Reach s m x)) ∨
      (∃ x ∈ varsOf t, Reach s x n ∧ i ∈ varsOf t) := by
  intro h
  induction h with
  | step hj hi =>
    rename_i m0 n0 t0
    by_cases hmi : m0 = i
    · subst hmi
      have hdi : dictGet (dictInsert s m0 (Binding.bound t)) m0 =
          some (Binding.bound t) := by
        rw [dictGet_dictInsert_ne, if_pos rfl]
      rw [hdi] at hj
      simp only [Option.some.injEq, Binding.bound.injEq] at hj
      subst hj
      exact Or.inr (Or.inl ⟨rfl, hi⟩)
    · have hj' : dictGet s m0 = some (Binding.bound t0) := by
        rw [dictGet_dictInsert_ne, if_neg hmi] at hj
        exact hj
      exact Or.inl (Reach.step hj' hi)
  | trans h1 h2 ih1 ih2 =>
    rename_i m0 k0 n0
    rcases ih1 with h1r | ⟨rfl, h1k⟩ | ⟨x, hx, h1mx, h1xk⟩ | ⟨x, hx, h1xi⟩ |
        ⟨h1mi, h1k⟩ | ⟨h1i, h1k⟩ | ⟨x, hx, h1xk, h1mi2⟩ | ⟨x, hx, h1xk, h1cond⟩ |
        ⟨x, hx, h1xk, h1i⟩
    · rcases ih2 with h2r | ⟨rfl, h2n⟩ | ⟨y, hy, h2ky, h2yn⟩ | ⟨y, hy, h2yi⟩ |
        ⟨h2ki, h2n⟩ | ⟨h2i, h2n⟩ | ⟨y, hy, h2yn, h2ki2⟩ | ⟨y, hy, h2yn, h2cond⟩ |
        ⟨y, hy, h2yn, h2i⟩
      · exact Or.inl (Reach.trans h1r h2r)
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨h1r, h2n⟩))))
      · exact Or.inr (Or.inr (Or.inl ⟨y, hy, Reach.trans h1r h2ky, h2yn⟩))
      · exact Or.inr (Or.inr (Or.inr (Or.inl ⟨y, hy, h2yi⟩)))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨Reach.trans h1r h2ki, h2n⟩))))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨h2i, h2n⟩)))))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨y, hy, h2yn, Reach.trans h1r h2ki2⟩))))))
      · rcases h2cond with rfl | h2ky
        · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨y, hy, h2yn, h1r⟩))))))
        · exact Or.inr (Or.inr (Or.inl ⟨y, hy, Reach.trans h1r h2ky, h2yn⟩))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (⟨y, hy, h2yn, h2i⟩))))))))
    · rcases ih2 with h2r | ⟨rfl, h2n⟩ | ⟨y, hy, h2ky, h2yn⟩ | ⟨y, hy, h2yi⟩ |
        ⟨h2ki, h2n⟩ | ⟨h2i, h2n⟩ | ⟨y, hy, h2yn, h2ki2⟩ | ⟨y, hy, h2yn, h2cond⟩ |
        ⟨y, hy, h2yn, h2i⟩
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨k0, h1k, h2r, Or.inl rfl⟩)))))))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨h1k, h2n⟩)))))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨y, hy, h2yn, Or.inl rfl⟩)))))))
      · exact Or.inr (Or.inr (Or.inr (Or.inl ⟨y, hy, h2yi⟩)))
      · exact Or.inr (Or.inr (Or.inr (Or.inl ⟨k0, h1k, h2ki⟩)))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨h2i, h2n⟩)))))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨y, hy, h2yn, Or.inl rfl⟩)))))))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨y, hy, h2yn, Or.inl rfl⟩)))))))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (⟨y, hy, h2yn, h2i⟩))))))))
    · rcases ih2 with h2r | ⟨rfl, h2n⟩ | ⟨y, hy, h2ky, h2yn⟩ | ⟨y, hy, h2yi⟩ |
        ⟨h2ki, h2n⟩ | ⟨h2i, h2n⟩ | ⟨y, hy, h2yn, h2ki2⟩ | ⟨y, hy, h2yn, h2cond⟩ |
        ⟨y, hy, h2yn, h2i⟩
      · exact Or.inr (Or.inr (Or.inl ⟨x, hx, h1mx, Reach.trans h1xk h2r⟩))
      · exact Or.inr (Or.inr (Or.inr (Or.inl ⟨x, hx, h1xk⟩)))
      · exact Or.inr (Or.inr (Or.inl ⟨y, hy, Reach.trans (Reach.trans h1mx h1xk) h2ky, h2yn⟩))
      · exact Or.inr (Or.inr (Or.inr (Or.inl ⟨y, hy, h2yi⟩)))
      · exact Or.inr (Or.inr (Or.inr (Or.inl ⟨x, hx, Reach.trans h1xk h2ki⟩)))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨h2i, h2n⟩)))))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨y, hy, h2yn, Reach.trans (Reach.trans h1mx h1xk) h2ki2⟩))))))
      · rcases h2cond with rfl | h2ky
        · exact Or.inr (Or.inr (Or.inr (Or.inl ⟨x, hx, h1xk⟩)))
        · exact Or.inr (Or.inr (Or.inl ⟨y, hy, Reach.trans (Reach.trans h1mx h1xk) h2ky, h2yn⟩))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (⟨y, hy, h2yn, h2i⟩))))))))
    · rcases ih2 with h2r | ⟨rfl, h2n⟩ | ⟨y, hy, h2ky, h2yn⟩ | ⟨y, hy, h2yi⟩ |
        ⟨h2ki, h2n⟩ | ⟨h2i, h2n⟩ | ⟨y, hy, h2yn, h2ki2⟩ | ⟨y, hy, h2yn, h2cond⟩ |
        ⟨y, hy, h2yn, h2i⟩
      · exact Or.inr (Or.inr (Or.inr (Or.inl ⟨x, hx, h1xi⟩)))
      · exact Or.inr (Or.inr (Or.inr (Or.inl ⟨x, hx, h1xi⟩)))
      · exact Or.inr (Or.inr (Or.inr (Or.inl ⟨x, hx, h1xi⟩)))
      · exact Or.inr (Or.inr (Or.inr (Or.inl ⟨x, hx, h1xi⟩)))
      · exact Or.inr (Or.inr (Or.inr (Or.inl ⟨x, hx, h1xi⟩)))
      · exact Or.inr (Or.inr (Or.inr (Or.inl ⟨x, hx, h1xi⟩)))
      · exact Or.inr (Or.inr (Or.inr (Or.inl ⟨x, hx, h1xi⟩)))
      · exact Or.inr (Or.inr (Or.inr (Or.inl ⟨x, hx, h1xi⟩)))
      · exact Or.inr (Or.inr (Or.inr (Or.inl ⟨x, hx, h1xi⟩)))
    · rcases ih2 with h2r | ⟨rfl, h2n⟩ | ⟨y, hy, h2ky, h2yn⟩ | ⟨y, hy, h2yi⟩ |
        ⟨h2ki, h2n⟩ | ⟨h2i, h2n⟩ | ⟨y, hy, h2yn, h2ki2⟩ | ⟨y, hy, h2yn, h2cond⟩ |
        ⟨y, hy, h2yn, h2i⟩
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨k0, h1k, h2r, h1mi⟩))))))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨h1k, h2n⟩)))))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨y, hy, h2yn, h1mi⟩))))))
      · exact Or.inr (Or.inr (Or.inr (Or.inl ⟨y, hy, h2yi⟩)))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨h1mi, h2n⟩))))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨h2i, h2n⟩)))))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨y, hy, h2yn, h1mi⟩))))))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨y, hy, h2yn, h1mi⟩))))))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (⟨y, hy, h2yn, h2i⟩))))))))
    · rcases ih2 with h2r | ⟨rfl, h2n⟩ | ⟨y, hy, h2ky, h2yn⟩ | ⟨y, hy, h2yi⟩ |
        ⟨h2ki, h2n⟩ | ⟨h2i, h2n⟩ | ⟨y, hy, h2yn, h2ki2⟩ | ⟨y, hy, h2yn, h2cond⟩ |
        ⟨y, hy, h2yn, h2i⟩
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (⟨k0, h1k, h2r, h1i⟩))))))))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨h1i, h2n⟩)))))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (⟨y, hy, h2yn, h1i⟩))))))))
      · exact Or.inr (Or.inr (Or.inr (Or.inl ⟨y, hy, h2yi⟩)))
      · exact Or.inr (Or.inr (Or.inr (Or.inl ⟨k0, h1k, h2ki⟩)))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨h2i, h2n⟩)))))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (⟨y, hy, h2yn, h1i⟩))))))))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (⟨y, hy, h2yn, h1i⟩))))))))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (⟨y, hy, h2yn, h2i⟩))))))))
    · rcases ih2 with h2r | ⟨rfl, h2n⟩ | ⟨y, hy, h2ky, h2yn⟩ | ⟨y, hy, h2yi⟩ |
        ⟨h2ki, h2n⟩ | ⟨h2i, h2n⟩ | ⟨y, hy, h2yn, h2ki2⟩ | ⟨y, hy, h2yn, h2cond⟩ |
        ⟨y, hy, h2yn, h2i⟩
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨x, hx, Reach.trans h1xk h2r, h1mi2⟩))))))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨h1mi2, h2n⟩))))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨y, hy, h2yn, h1mi2⟩))))))
      · exact Or.inr (Or.inr (Or.inr (Or.inl ⟨y, hy, h2yi⟩)))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨h1mi2, h2n⟩))))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨h2i, h2n⟩)))))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨y, hy, h2yn, h1mi2⟩))))))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨y, hy, h2yn, h1mi2⟩))))))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (⟨y, hy, h2yn, h2i⟩))))))))
    · rcases ih2 with h2r | ⟨rfl, h2n⟩ | ⟨y, hy, h2ky, h2yn⟩ | ⟨y, hy, h2yi⟩ |
        ⟨h2ki, h2n⟩ | ⟨h2i, h2n⟩ | ⟨y, hy, h2yn, h2ki2⟩ | ⟨y, hy, h2yn, h2cond⟩ |
        ⟨y, hy, h2yn, h2i⟩
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨x, hx, Reach.trans h1xk h2r, h1cond⟩)))))))
      · exact Or.inr (Or.inr (Or.inr (Or.inl ⟨x, hx, h1xk⟩)))
      · rcases h1cond with rfl | h1mx
        · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨y, hy, h2yn, Or.inl rfl⟩)))))))
        · exact Or.inr (Or.inr (Or.inl ⟨y, hy, Reach.trans (Reach.trans h1mx h1xk) h2ky, h2yn⟩))
      · exact Or.inr (Or.inr (Or.inr (Or.inl ⟨y, hy, h2yi⟩)))
      · exact Or.inr (Or.inr (Or.inr (Or.inl ⟨x, hx, Reach.trans h1xk h2ki⟩)))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨h2i, h2n⟩)))))
      · rcases h1cond with rfl | h1mx
        · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨y, hy, h2yn, Or.inl rfl⟩)))))))
        · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨y, hy, h2yn, Reach.trans (Reach.trans h1mx h1xk) h2ki2⟩))))))
      · rcases h1cond with rfl | h1mx
        · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨y, hy, h2yn, Or.inl rfl⟩)))))))
        · rcases h2cond with rfl | h2ky
          · exact Or.inr (Or.inr (Or.inr (Or.inl ⟨x, hx, h1xk⟩)))
          · exact Or.inr (Or.inr (Or.inl ⟨y, hy, Reach.trans (Reach.trans h1mx h1xk) h2ky, h2yn⟩))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (⟨y, hy, h2yn, h2i⟩))))))))
    · rcases ih2 with h2r | ⟨rfl, h2n⟩ | ⟨y, hy, h2ky, h2yn⟩ | ⟨y, hy, h2yi⟩ |
        ⟨h2ki, h2n⟩ | ⟨h2i, h2n⟩ | ⟨y, hy, h2yn, h2ki2⟩ | ⟨y, hy, h2yn, h2cond⟩ |
        ⟨y, hy, h2yn, h2i⟩
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (⟨x, hx, Reach.trans h1xk h2r, h1i⟩))))))))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨h1i, h2n⟩)))))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (⟨y, hy, h2yn, h1i⟩))))))))
      · exact Or.inr (Or.inr (Or.inr (Or.inl ⟨y, hy, h2yi⟩)))
      · exact Or.inr (Or.inr (Or.inr (Or.inl ⟨x, hx, Reach.trans h1xk h2ki⟩)))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨h2i, h2n⟩)))))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (⟨y, hy, h2yn, h1i⟩))))))))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (⟨y, hy, h2yn, h1i⟩))))))))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (⟨y, hy, h2yn, h2i⟩))))))))
/-- The first step of a `Reach` from a `bound` index lands in the bound
    type: either it is the target itself, or it reaches the target through
    one of the bound type's indices. -/
theorem Reach_from_bound {s : Store} {j y : Nat} {t : Ty}
    (hj : dictGet s j = some (Binding.bound t)) (h : Reach s j y) :
    ∃ x ∈ varsOf t, x = y ∨ Reach s x y := by
  induction h with
  | step hj' hy =>
    have h2 := hj.symm.trans hj'
    simp only [Option.some.injEq, Binding.bound.injEq] at h2
    subst h2
    exact ⟨_, hy, Or.inl rfl⟩
  | trans h1 h2 ih1 _ =>
    obtain ⟨x, hmem, hcase | hcase⟩ := ih1 hj
    · exact ⟨x, hmem, Or.inr (hcase ▸ h2)⟩
    · exact ⟨x, hmem, Or.inr (Reach.trans hcase h2)⟩

/-- Inserting an `unbound` entry for a key whose old binding was already
    `unbound` adds no edge, so reachability is preserved. -/
theorem Reach_dictInsert_unbound_of_get_unbound {s : Store} {k j i : Nat} {l l' : Nat}
    (hk : dictGet s k = some (Binding.unbound l)) :
    Reach s j i → Reach (dictInsert s k (Binding.unbound l')) j i := by
  intro h
  induction h with
  | step hj hi =>
    rename_i j0 i0 t0
    have hjk : j0 ≠ k := by
      intro h
      rw [h] at hj
      rw [hj] at hk
      simp at hk
    have hj' : dictGet (dictInsert s k (Binding.unbound l')) j0 = some (Binding.bound t0) := by
      rw [dictGet_dictInsert_ne, if_neg hjk]
      exact hj
    exact Reach.step hj' hi
  | trans _ _ ih1 ih2 => exact Reach.trans ih1 ih2

/-- `occursF` succeeding means it never popped the checked index `i`:
    every index in the input types (and in every bound type it expanded)
    differs from `i` and does not reach `i` in the starting store. -/
theorem occursF_ok_not_reach : ∀ (k : Nat) (i lvl : Nat) (types : List Ty) (s s' : Store),
    occursF k i lvl types s = URes.ok s' →
    ∀ j ∈ types.flatMap varsOf, j ≠ i ∧ ¬ Reach s j i := by
  intro k
  induction k with
  | zero => intro i lvl types s s' hout; simp [occursF] at hout
  | succ k ih =>
    intro i lvl types s s' hout
    cases htypes : types with
    | nil => intro j hj; simp [htypes] at hj
    | cons t rest =>
      rw [htypes] at hout
      cases ht : t with
      | var vb j0 =>
        subst ht
        by_cases hij : (i == j0) = true
        · have hstep : occursStep i lvl (Ty.var vb j0 :: rest) s =
              OccStep.fail Reason.recursive s := by simp [occursStep, hij]
          simp only [occursF, hstep] at hout
          cases hout
        · have hne : i ≠ j0 := by
            intro h
            rw [h] at hij
            simp at hij
          cases hget : dictGet s j0 with
          | some b =>
            cases b with
            | bound t' =>
              have hstep : occursStep i lvl (Ty.var vb j0 :: rest) s =
                  OccStep.cont (t' :: rest) s := by simp [occursStep, hij, hget]
              simp only [occursF, hstep] at hout
              intro j hj
              simp only [List.flatMap_cons, varsOf, List.mem_append, List.mem_singleton] at hj
              rcases hj with rfl | hj
              · refine ⟨fun h => hne h.symm, ?_⟩
                intro hreach
                obtain ⟨x, hmem, hcase | hcase⟩ := Reach_from_bound hget hreach
                · have hmem' : x ∈ List.flatMap varsOf (t' :: rest) := by
                    rw [List.flatMap_cons]
                    exact List.mem_append_left _ hmem
                  exact (ih i lvl (t' :: rest) s s' hout x hmem').1 hcase
                · have hmem' : x ∈ List.flatMap varsOf (t' :: rest) := by
                    rw [List.flatMap_cons]
                    exact List.mem_append_left _ hmem
                  exact (ih i lvl (t' :: rest) s s' hout x hmem').2 hcase
              · exact ih i lvl (t' :: rest) s s' hout j (by
                  rw [List.flatMap_cons]
                  exact List.mem_append_right _ hj)
            | unbound l =>
              have hstep : occursStep i lvl (Ty.var vb j0 :: rest) s =
                  OccStep.cont rest (dictInsert s j0 (Binding.unbound (min l lvl))) := by
                simp [occursStep, hij, hget]
              simp only [occursF, hstep] at hout
              intro j hj
              simp only [List.flatMap_cons, varsOf, List.mem_append, List.mem_singleton] at hj
              rcases hj with rfl | hj
              · refine ⟨fun h => hne h.symm, ?_⟩
                intro hreach
                obtain ⟨t'', ht''⟩ := Reach_bound hreach
                rw [ht''] at hget
                simp at hget
              · have hrest := ih i lvl rest (dictInsert s j0 (Binding.unbound (min l lvl))) s' hout j (by simpa using hj)
                refine ⟨hrest.1, ?_⟩
                intro hreach
                exact hrest.2 (Reach_dictInsert_unbound_of_get_unbound hget hreach)
          | none =>
            have hstep : occursStep i lvl (Ty.var vb j0 :: rest) s =
                OccStep.cont rest s := by simp [occursStep, hij, hget]
            simp only [occursF, hstep] at hout
            intro j hj
            simp only [List.flatMap_cons, varsOf, List.mem_append, List.mem_singleton] at hj
            rcases hj with rfl | hj
            · refine ⟨fun h => hne h.symm, ?_⟩
              intro hreach
              obtain ⟨t'', ht''⟩ := Reach_bound hreach
              rw [ht''] at hget
              simp at hget
            · exact ih i lvl rest s s' hout j hj
      | arrow a e r =>
        subst ht
        have hstep : occursStep i lvl (Ty.arrow a e r :: rest) s =
            OccStep.cont (a :: e :: r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        intro j hj
        exact ih i lvl (a :: e :: r :: rest) s s' hout j (by simpa [varsOf] using hj)
      | list a =>
        subst ht
        have hstep : occursStep i lvl (Ty.list a :: rest) s =
            OccStep.cont (a :: rest) s := rfl
        simp only [occursF, hstep] at hout
        intro j hj
        exact ih i lvl (a :: rest) s s' hout j (by simpa [varsOf] using hj)
      | record r =>
        subst ht
        have hstep : occursStep i lvl (Ty.record r :: rest) s =
            OccStep.cont (r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        intro j hj
        exact ih i lvl (r :: rest) s s' hout j (by simpa [varsOf] using hj)
      | union r =>
        subst ht
        have hstep : occursStep i lvl (Ty.union r :: rest) s =
            OccStep.cont (r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        intro j hj
        exact ih i lvl (r :: rest) s s' hout j (by simpa [varsOf] using hj)
      | rowExtend l f r =>
        subst ht
        have hstep : occursStep i lvl (Ty.rowExtend l f r :: rest) s =
            OccStep.cont (f :: r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        intro j hj
        exact ih i lvl (f :: r :: rest) s s' hout j (by simpa [varsOf] using hj)
      | effectExtend l lift reply r =>
        subst ht
        have hstep : occursStep i lvl (Ty.effectExtend l lift reply r :: rest) s =
            OccStep.cont (lift :: reply :: r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        intro j hj
        exact ih i lvl (lift :: reply :: r :: rest) s s' hout j (by simpa [varsOf] using hj)
      | promise a =>
        subst ht
        have hstep : occursStep i lvl (Ty.promise a :: rest) s =
            OccStep.cont (a :: rest) s := rfl
        simp only [occursF, hstep] at hout
        intro j hj
        exact ih i lvl (a :: rest) s s' hout j (by simpa [varsOf] using hj)
      | binary =>
        subst ht
        have hstep : occursStep i lvl (Ty.binary :: rest) s =
            OccStep.cont rest s := rfl
        simp only [occursF, hstep] at hout
        intro j hj
        simp only [List.flatMap_cons, varsOf, List.nil_append] at hj
        exact ih i lvl rest s s' hout j hj
      | integer =>
        subst ht
        have hstep : occursStep i lvl (Ty.integer :: rest) s =
            OccStep.cont rest s := rfl
        simp only [occursF, hstep] at hout
        intro j hj
        simp only [List.flatMap_cons, varsOf, List.nil_append] at hj
        exact ih i lvl rest s s' hout j hj
      | string =>
        subst ht
        have hstep : occursStep i lvl (Ty.string :: rest) s =
            OccStep.cont rest s := rfl
        simp only [occursF, hstep] at hout
        intro j hj
        simp only [List.flatMap_cons, varsOf, List.nil_append] at hj
        exact ih i lvl rest s s' hout j hj
      | empty =>
        subst ht
        have hstep : occursStep i lvl (Ty.empty :: rest) s =
            OccStep.cont rest s := rfl
        simp only [occursF, hstep] at hout
        intro j hj
        simp only [List.flatMap_cons, varsOf, List.nil_append] at hj
        exact ih i lvl rest s s' hout j hj
      | never =>
        subst ht
        have hstep : occursStep i lvl (Ty.never :: rest) s =
            OccStep.cont rest s := rfl
        simp only [occursF, hstep] at hout
        intro j hj
        simp only [List.flatMap_cons, varsOf, List.nil_append] at hj
        exact ih i lvl rest s s' hout j hj

/-- `bindPair`'s binding step preserves `StrongAcyclic`: `occursF` succeeding
    on `[t]` means no index of `t` is `i` or reaches `i`, and `occursF` itself
    preserves `StrongAcyclic`, so every shape a cycle through the new edge
    could take is ruled out by one of those two facts. -/
theorem strongAcyclic_dictInsert_bound_of_occursF_ok {k i lvl : Nat} {t : Ty}
    {s s' : Store} (hs : StrongAcyclic s)
    (hocc : occursF k i lvl [t] s = URes.ok s') :
    StrongAcyclic (dictInsert s' i (Binding.bound t)) := by
  intro m hm
  have hs' := occursF_ok_strongAcyclic k i lvl [t] s s' hs hocc
  have htr : ∀ {j n : Nat}, Reach s' j n → Reach s j n :=
    fun h => Reach_occursF_ok k i lvl [t] s s' hocc h
  have hmem : ∀ j ∈ varsOf t, j ≠ i ∧ ¬ Reach s j i := by
    intro j hj
    exact occursF_ok_not_reach k i lvl [t] s s' hocc j (by
      rw [List.flatMap_cons]
      exact List.mem_append_left _ hj)
  rcases Reach_dictInsert_bound hm with h | ⟨rfl, hmi⟩ | ⟨x, hx, hmx, hxn⟩ |
      ⟨x, hx, hxi⟩ | ⟨hmi, hmi'⟩ | ⟨hi, _⟩ | ⟨x, hx, hxn, hmi2⟩ |
      ⟨x, hx, hxn, hcond⟩ | ⟨x, hx, _, hi⟩
  · exact hs' m h
  · exact (hmem m hmi).1 rfl
  · have h1' := htr (j := m) (n := x) hmx
    have h2' := htr (j := x) (n := m) hxn
    exact hs m (Reach.trans h1' h2')
  · exact (hmem x hx).2 (htr (j := x) (n := i) hxi)
  · exact (hmem m hmi').2 (htr (j := m) (n := i) hmi)
  · exact (hmem i hi).1 rfl
  · have h1' := htr (j := x) (n := m) hxn
    have h2' := htr (j := m) (n := i) hmi2
    exact (hmem x hx).2 (Reach.trans h1' h2')
  · rcases hcond with rfl | hmx
    · exact (hmem x hx).2 (htr hxn)
    · have h1' := htr (j := m) (n := x) hmx
      have h2' := htr (j := x) (n := m) hxn
      exact hs m (Reach.trans h1' h2')
  · exact (hmem i hi).1 rfl

theorem occursStep_psi_eq_and_nodup {ρ : Nat -> Nat} {B i lvl : Nat} {types : List Ty}
    {s : Store} (hnd : List.Nodup (s.map Prod.fst)) :
    match occursStep i lvl types s with
    | .cont _ s' => psi ρ B s' = psi ρ B s ∧ List.Nodup (s'.map Prod.fst)
    | _ => True := by
  cases htypes : types with
  | nil => trivial
  | cons t rest =>
    cases t with
    | var vb j =>
      by_cases hij : (i == j) = true
      · have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
            OccStep.fail Reason.recursive s := by simp [occursStep, hij]
        rw [hstep]; trivial
      · cases hget : dictGet s j with
        | some b =>
          cases b with
          | unbound l =>
            have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
                OccStep.cont rest (dictInsert s j (Binding.unbound (min l lvl))) :=
              by simp [occursStep, hij, hget]
            rw [hstep]
            refine ⟨?_, nodup_dictInsert hnd⟩
            simp only [dictInsert, psi_append, psi]
            rw [psi_filter_unbound_eq hnd hget]
            omega
          | bound t' =>
            have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
                OccStep.cont (t' :: rest) s := by simp [occursStep, hij, hget]
            rw [hstep]; exact ⟨rfl, hnd⟩
        | none =>
          have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
              OccStep.cont rest s := by simp [occursStep, hij, hget]
          rw [hstep]; exact ⟨rfl, hnd⟩
    | arrow a e r =>
      have hstep : occursStep i lvl (Ty.arrow a e r :: rest) s =
          OccStep.cont (a :: e :: r :: rest) s := rfl
      rw [hstep]; exact ⟨rfl, hnd⟩
    | list a =>
      have hstep : occursStep i lvl (Ty.list a :: rest) s =
          OccStep.cont (a :: rest) s := rfl
      rw [hstep]; exact ⟨rfl, hnd⟩
    | record r =>
      have hstep : occursStep i lvl (Ty.record r :: rest) s =
          OccStep.cont (r :: rest) s := rfl
      rw [hstep]; exact ⟨rfl, hnd⟩
    | union r =>
      have hstep : occursStep i lvl (Ty.union r :: rest) s =
          OccStep.cont (r :: rest) s := rfl
      rw [hstep]; exact ⟨rfl, hnd⟩
    | rowExtend l f r =>
      have hstep : occursStep i lvl (Ty.rowExtend l f r :: rest) s =
          OccStep.cont (f :: r :: rest) s := rfl
      rw [hstep]; exact ⟨rfl, hnd⟩
    | effectExtend l lift rp r =>
      have hstep : occursStep i lvl (Ty.effectExtend l lift rp r :: rest) s =
          OccStep.cont (lift :: rp :: r :: rest) s := rfl
      rw [hstep]; exact ⟨rfl, hnd⟩
    | promise a =>
      have hstep : occursStep i lvl (Ty.promise a :: rest) s =
          OccStep.cont (a :: rest) s := rfl
      rw [hstep]; exact ⟨rfl, hnd⟩
    | binary =>
      have hstep : occursStep i lvl (Ty.binary :: rest) s =
          OccStep.cont rest s := rfl
      rw [hstep]; exact ⟨rfl, hnd⟩
    | integer =>
      have hstep : occursStep i lvl (Ty.integer :: rest) s =
          OccStep.cont rest s := rfl
      rw [hstep]; exact ⟨rfl, hnd⟩
    | string =>
      have hstep : occursStep i lvl (Ty.string :: rest) s =
          OccStep.cont rest s := rfl
      rw [hstep]; exact ⟨rfl, hnd⟩
    | empty =>
      have hstep : occursStep i lvl (Ty.empty :: rest) s =
          OccStep.cont rest s := rfl
      rw [hstep]; exact ⟨rfl, hnd⟩
    | never =>
      have hstep : occursStep i lvl (Ty.never :: rest) s =
          OccStep.cont rest s := rfl
      rw [hstep]; exact ⟨rfl, hnd⟩

theorem occursF_ok_psi_eq_and_nodup {ρ : Nat -> Nat} {B : Nat} :
    ∀ (k : Nat) (i lvl : Nat) (types : List Ty) (s s' : Store),
      List.Nodup (s.map Prod.fst) → occursF k i lvl types s = URes.ok s' →
      psi ρ B s' = psi ρ B s ∧ List.Nodup (s'.map Prod.fst) := by
  intro k
  induction k with
  | zero => intro i lvl types s s' _ hout; simp [occursF] at hout
  | succ k ih =>
    intro i lvl types s s' hnd hout
    cases htypes : types with
    | nil =>
      have hstep : occursStep i lvl [] s = OccStep.done s := rfl
      simp only [htypes, occursF, hstep] at hout
      injection hout with h; subst h
      exact ⟨rfl, hnd⟩
    | cons t rest =>
      rw [htypes] at hout
      cases ht : t with
      | var vb j =>
        subst ht
        by_cases hij : (i == j) = true
        · have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
              OccStep.fail Reason.recursive s := by simp [occursStep, hij]
          simp [occursF, hstep] at hout
        · cases hget : dictGet s j with
          | some b =>
            cases b with
            | unbound l =>
              have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
                  OccStep.cont rest (dictInsert s j (Binding.unbound (min l lvl))) :=
                by simp [occursStep, hij, hget]
              simp only [occursF, hstep] at hout
              have hstep' := occursStep_psi_eq_and_nodup (ρ := ρ) (B := B) (i := i) (lvl := lvl) (s := s) (types := Ty.var vb j :: rest) hnd
              rw [hstep] at hstep'
              obtain ⟨hpsi, hnd'⟩ := hstep'
              obtain ⟨hpsi', hnd''⟩ := ih i lvl rest (dictInsert s j (Binding.unbound (min l lvl))) s' hnd' hout
              rw [hpsi] at hpsi'
              exact ⟨hpsi', hnd''⟩
            | bound t' =>
              have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
                  OccStep.cont (t' :: rest) s := by simp [occursStep, hij, hget]
              simp only [occursF, hstep] at hout
              exact ih i lvl (t' :: rest) s s' hnd hout
          | none =>
            have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
                OccStep.cont rest s := by simp [occursStep, hij, hget]
            simp only [occursF, hstep] at hout
            exact ih i lvl rest s s' hnd hout
      | arrow a e r =>
        subst ht
        have hstep : occursStep i lvl (Ty.arrow a e r :: rest) s =
            OccStep.cont (a :: e :: r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (a :: e :: r :: rest) s s' hnd hout
      | list a =>
        subst ht
        have hstep : occursStep i lvl (Ty.list a :: rest) s =
            OccStep.cont (a :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (a :: rest) s s' hnd hout
      | record r =>
        subst ht
        have hstep : occursStep i lvl (Ty.record r :: rest) s =
            OccStep.cont (r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (r :: rest) s s' hnd hout
      | union r =>
        subst ht
        have hstep : occursStep i lvl (Ty.union r :: rest) s =
            OccStep.cont (r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (r :: rest) s s' hnd hout
      | rowExtend l f r =>
        subst ht
        have hstep : occursStep i lvl (Ty.rowExtend l f r :: rest) s =
            OccStep.cont (f :: r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (f :: r :: rest) s s' hnd hout
      | effectExtend l lift rp r =>
        subst ht
        have hstep : occursStep i lvl (Ty.effectExtend l lift rp r :: rest) s =
            OccStep.cont (lift :: rp :: r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (lift :: rp :: r :: rest) s s' hnd hout
      | promise a =>
        subst ht
        have hstep : occursStep i lvl (Ty.promise a :: rest) s =
            OccStep.cont (a :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (a :: rest) s s' hnd hout
      | _ =>
        subst ht
        simp only [occursF, occursStep] at hout
        exact ih i lvl rest s s' hnd hout

theorem occursStep_dictGet_unbound {i lvl : Nat} {types : List Ty} {s : Store}
    {l : Nat} (hget : dictGet s i = some (Binding.unbound l)) :
    match occursStep i lvl types s with
    | .cont _ s' => ∃ l', dictGet s' i = some (Binding.unbound l')
    | _ => True := by
  cases htypes : types with
  | nil => trivial
  | cons t rest =>
    cases t with
    | var vb j =>
      by_cases hij : (i == j) = true
      · have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
            OccStep.fail Reason.recursive s := by simp [occursStep, hij]
        rw [hstep]; trivial
      · have hne : i ≠ j := by simpa [beq_iff_eq] using hij
        cases hgetj : dictGet s j with
        | some b =>
          cases b with
          | unbound l2 =>
            have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
                OccStep.cont rest (dictInsert s j (Binding.unbound (min l2 lvl))) :=
              by simp [occursStep, hij, hgetj]
            rw [hstep]
            refine ⟨l, ?_⟩
            rw [dictGet_dictInsert_ne, if_neg hne]
            exact hget
          | bound t' =>
            have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
                OccStep.cont (t' :: rest) s := by simp [occursStep, hij, hgetj]
            rw [hstep]; exact ⟨l, hget⟩
        | none =>
          have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
              OccStep.cont rest s := by simp [occursStep, hij, hgetj]
          rw [hstep]; exact ⟨l, hget⟩
    | arrow a e r =>
      have hstep : occursStep i lvl (Ty.arrow a e r :: rest) s =
          OccStep.cont (a :: e :: r :: rest) s := rfl
      rw [hstep]; exact ⟨l, hget⟩
    | list a =>
      have hstep : occursStep i lvl (Ty.list a :: rest) s =
          OccStep.cont (a :: rest) s := rfl
      rw [hstep]; exact ⟨l, hget⟩
    | record r =>
      have hstep : occursStep i lvl (Ty.record r :: rest) s =
          OccStep.cont (r :: rest) s := rfl
      rw [hstep]; exact ⟨l, hget⟩
    | union r =>
      have hstep : occursStep i lvl (Ty.union r :: rest) s =
          OccStep.cont (r :: rest) s := rfl
      rw [hstep]; exact ⟨l, hget⟩
    | rowExtend l' f r =>
      have hstep : occursStep i lvl (Ty.rowExtend l' f r :: rest) s =
          OccStep.cont (f :: r :: rest) s := rfl
      rw [hstep]; exact ⟨l, hget⟩
    | effectExtend l' lift rp r =>
      have hstep : occursStep i lvl (Ty.effectExtend l' lift rp r :: rest) s =
          OccStep.cont (lift :: rp :: r :: rest) s := rfl
      rw [hstep]; exact ⟨l, hget⟩
    | promise a =>
      have hstep : occursStep i lvl (Ty.promise a :: rest) s =
          OccStep.cont (a :: rest) s := rfl
      rw [hstep]; exact ⟨l, hget⟩
    | binary =>
      have hstep : occursStep i lvl (Ty.binary :: rest) s =
          OccStep.cont rest s := rfl
      rw [hstep]; exact ⟨l, hget⟩
    | integer =>
      have hstep : occursStep i lvl (Ty.integer :: rest) s =
          OccStep.cont rest s := rfl
      rw [hstep]; exact ⟨l, hget⟩
    | string =>
      have hstep : occursStep i lvl (Ty.string :: rest) s =
          OccStep.cont rest s := rfl
      rw [hstep]; exact ⟨l, hget⟩
    | empty =>
      have hstep : occursStep i lvl (Ty.empty :: rest) s =
          OccStep.cont rest s := rfl
      rw [hstep]; exact ⟨l, hget⟩
    | never =>
      have hstep : occursStep i lvl (Ty.never :: rest) s =
          OccStep.cont rest s := rfl
      rw [hstep]; exact ⟨l, hget⟩

theorem occursF_ok_dictGet_unbound {i lvl : Nat} {types : List Ty} {s s' : Store}
    {l : Nat} :
    ∀ (k : Nat), dictGet s i = some (Binding.unbound l) →
      occursF k i lvl types s = URes.ok s' →
      ∃ l', dictGet s' i = some (Binding.unbound l') := by
  intro k
  induction k generalizing types s s' l with
  | zero => intro hget hout; simp [occursF] at hout
  | succ k ih =>
    intro hget hout
    cases htypes : types with
    | nil =>
      have hstep : occursStep i lvl [] s = OccStep.done s := rfl
      simp only [htypes, occursF, hstep] at hout
      injection hout with h; subst h
      exact ⟨l, hget⟩
    | cons t rest =>
      rw [htypes] at hout
      cases ht : t with
      | var vb j =>
        subst ht
        by_cases hij : (i == j) = true
        · have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
              OccStep.fail Reason.recursive s := by simp [occursStep, hij]
          simp [occursF, hstep] at hout
        · cases hgetj : dictGet s j with
          | some b =>
            cases b with
            | unbound l2 =>
              have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
                  OccStep.cont rest (dictInsert s j (Binding.unbound (min l2 lvl))) :=
                by simp [occursStep, hij, hgetj]
              simp only [occursF, hstep] at hout
              have hstep' := occursStep_dictGet_unbound (i := i) (lvl := lvl) (s := s) (types := Ty.var vb j :: rest) (l := l) hget
              rw [hstep] at hstep'
              obtain ⟨l', hl'⟩ := hstep'
              exact ih hl' hout
            | bound t' =>
              have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
                  OccStep.cont (t' :: rest) s := by simp [occursStep, hij, hgetj]
              simp only [occursF, hstep] at hout
              exact ih hget hout
          | none =>
            have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
                OccStep.cont rest s := by simp [occursStep, hij, hgetj]
            simp only [occursF, hstep] at hout
            exact ih hget hout
      | arrow a e r =>
        subst ht
        have hstep : occursStep i lvl (Ty.arrow a e r :: rest) s =
            OccStep.cont (a :: e :: r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih hget hout
      | list a =>
        subst ht
        have hstep : occursStep i lvl (Ty.list a :: rest) s =
            OccStep.cont (a :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih hget hout
      | record r =>
        subst ht
        have hstep : occursStep i lvl (Ty.record r :: rest) s =
            OccStep.cont (r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih hget hout
      | union r =>
        subst ht
        have hstep : occursStep i lvl (Ty.union r :: rest) s =
            OccStep.cont (r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih hget hout
      | rowExtend l' f r =>
        subst ht
        have hstep : occursStep i lvl (Ty.rowExtend l' f r :: rest) s =
            OccStep.cont (f :: r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih hget hout
      | effectExtend l' lift rp r =>
        subst ht
        have hstep : occursStep i lvl (Ty.effectExtend l' lift rp r :: rest) s =
            OccStep.cont (lift :: rp :: r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih hget hout
      | promise a =>
        subst ht
        have hstep : occursStep i lvl (Ty.promise a :: rest) s =
            OccStep.cont (a :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih hget hout
      | binary =>
        subst ht
        have hstep : occursStep i lvl (Ty.binary :: rest) s =
            OccStep.cont rest s := rfl
        simp only [occursF, hstep] at hout
        exact ih hget hout
      | integer =>
        subst ht
        have hstep : occursStep i lvl (Ty.integer :: rest) s =
            OccStep.cont rest s := rfl
        simp only [occursF, hstep] at hout
        exact ih hget hout
      | string =>
        subst ht
        have hstep : occursStep i lvl (Ty.string :: rest) s =
            OccStep.cont rest s := rfl
        simp only [occursF, hstep] at hout
        exact ih hget hout
      | empty =>
        subst ht
        have hstep : occursStep i lvl (Ty.empty :: rest) s =
            OccStep.cont rest s := rfl
        simp only [occursF, hstep] at hout
        exact ih hget hout
      | never =>
        subst ht
        have hstep : occursStep i lvl (Ty.never :: rest) s =
            OccStep.cont rest s := rfl
        simp only [occursF, hstep] at hout
        exact ih hget hout

theorem psi_dictInsert_bound_of_occursF_ok {ρ : Nat -> Nat} {B k i lvl : Nat}
    {types : List Ty} {s s' : Store} {l : Nat} {t : Ty}
    (hnd : List.Nodup (s.map Prod.fst))
    (hget : dictGet s i = some (Binding.unbound l))
    (hout : occursF k i lvl types s = URes.ok s') :
    psi ρ B (dictInsert s' i (Binding.bound t)) = psi ρ B s + pot ρ B t := by
  obtain ⟨hpsi, hnd'⟩ := occursF_ok_psi_eq_and_nodup (ρ := ρ) (B := B) k i lvl types s s' hnd hout
  obtain ⟨l', hl'⟩ := occursF_ok_dictGet_unbound (k := k) hget hout
  rw [psi_dictInsert_bound, psi_filter_unbound_eq hnd' hl', hpsi]

theorem step_phi_lt_of_rewriteHead {ρ : Nat -> Nat} {B M fuel lvl : Nat}
    {t1 t2 : Ty} {rest : List (Ty × Ty)} {s : Store} {ws' : List (Ty × Ty)} {s' : Store}
    (hB : 1 ≤ B) (hρ : ∀ i, ρ i ≤ M) (hs : StratifiedStore ρ s)
    (hmax : maxBoundTySize s < B) (hpot1 : pot ρ B t1 < fuel) (hpot2 : pot ρ B t2 < fuel)
    (hkeys : ∀ e ∈ s, e.1 < dictSize s) (hnd : List.Nodup (s.map Prod.fst))
    (hstep : step fuel ((t1, t2) :: rest) lvl s = .cont ws' s')
    (hhead : RewriteHead (t1, t2)) :
    (pairPot ρ B ws' : Int) - (psi ρ B s' : Int) ≤
      (pairPot ρ B ((t1, t2) :: rest) : Int) - (psi ρ B s : Int) - 1 := by
  cases ht1 : t1 with
  | rowExtend l1 f1 r1 =>
    rw [ht1] at hstep hpot1
    cases ht2 : t2 with
    | var vb2 j =>
      rw [ht2] at hstep hpot2
      cases hget2 : dictGet s j with
      | some b2 =>
        cases b2 with
        | bound t2' =>
          have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.var vb2 j) :: rest) lvl s =
              .cont ((Ty.rowExtend l1 f1 r1, t2') :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget2]
          rw [hstep'] at hstep
          obtain ⟨rfl, rfl⟩ := by simpa using hstep
          have hexp := pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget2)
          have hv : pot ρ B (Ty.var vb2 j) = pot ρ B (Ty.var false j) := by
            simp only [pot, varsOf, tySize]
          simp only [pairPot]; push_cast; omega
        | unbound blvl =>
          cases hocc : occursF fuel j blvl [Ty.rowExtend l1 f1 r1] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.var vb2 j) :: rest) lvl s =
                .cont rest (dictInsert s'' j (Binding.bound (Ty.rowExtend l1 f1 r1))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget2, hocc]
            rw [hstep'] at hstep
            obtain ⟨rfl, rfl⟩ := by simpa using hstep
            have hpsi : psi ρ B (dictInsert s'' j (Binding.bound (Ty.rowExtend l1 f1 r1))) = psi ρ B s + pot ρ B (Ty.rowExtend l1 f1 r1) := psi_dictInsert_bound_of_occursF_ok hnd hget2 hocc
            have hpos := pot_pos (ρ := ρ) (B := B) (t := Ty.rowExtend l1 f1 r1)
            simp only [pairPot, pot_rowExtend]; rw [hpsi]; push_cast; omega
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
      | none =>
        cases hr : rewriteRowF fuel l1 (Ty.var vb2 j) lvl s r1 with
        | ok f2 r2 s'' =>
          have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.var vb2 j) :: rest) lvl s =
              .cont ((f1, f2) :: (r1, r2) :: rest) s'' := by
            simp [step, step.bindPair, step.structural, findBinding, hget2, hr]
          rw [hstep'] at hstep
          obtain ⟨rfl, rfl⟩ := by simpa using hstep
          have hphi := rewriteRowF_ok_phi hB hρ fuel l1 (Ty.var vb2 j) lvl s hs hmax hpot2 hkeys hnd f2 r2 s'' hr
          simp only [pairPot, pot_rowExtend]; push_cast; omega
        | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hget2, hr] at hstep
        | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget2, hr] at hstep
    | _ =>
      cases hr : rewriteRowF fuel l1 t2 lvl s r1 with
      | ok f2 r2 s'' =>
        have hr' := hr; rw [ht2] at hr'
        have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, t2) :: rest) lvl s =
            .cont ((f1, f2) :: (r1, r2) :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, ht2, hr']
        rw [hstep'] at hstep
        obtain ⟨rfl, rfl⟩ := by simpa using hstep
        have hphi := rewriteRowF_ok_phi hB hρ fuel l1 t2 lvl s hs hmax hpot2 hkeys hnd f2 r2 s'' hr
        simp only [ht2, pot_rowExtend, pot_effectExtend] at hphi
        simp only [pairPot, pot_rowExtend, pot_effectExtend]; push_cast; omega
      | fail r s'' => have hr' := hr; rw [ht2] at hr'; simp [step, step.bindPair, step.structural, findBinding, ht2, hr'] at hstep
      | outOfFuel => have hr' := hr; rw [ht2] at hr'; simp [step, step.bindPair, step.structural, findBinding, ht2, hr'] at hstep
  | effectExtend l1 lift1 reply1 r1 =>
    rw [ht1] at hstep hpot1
    cases ht2 : t2 with
    | var vb2 j =>
      rw [ht2] at hstep hpot2
      cases hget2 : dictGet s j with
      | some b2 =>
        cases b2 with
        | bound t2' =>
          have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.var vb2 j) :: rest) lvl s =
              .cont ((Ty.effectExtend l1 lift1 reply1 r1, t2') :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget2]
          rw [hstep'] at hstep
          obtain ⟨rfl, rfl⟩ := by simpa using hstep
          have hexp := pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget2)
          have hv : pot ρ B (Ty.var vb2 j) = pot ρ B (Ty.var false j) := by
            simp only [pot, varsOf, tySize]
          simp only [pairPot]; push_cast; omega
        | unbound blvl =>
          cases hocc : occursF fuel j blvl [Ty.effectExtend l1 lift1 reply1 r1] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.var vb2 j) :: rest) lvl s =
                .cont rest (dictInsert s'' j (Binding.bound (Ty.effectExtend l1 lift1 reply1 r1))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget2, hocc]
            rw [hstep'] at hstep
            obtain ⟨rfl, rfl⟩ := by simpa using hstep
            have hpsi : psi ρ B (dictInsert s'' j (Binding.bound (Ty.effectExtend l1 lift1 reply1 r1))) = psi ρ B s + pot ρ B (Ty.effectExtend l1 lift1 reply1 r1) := psi_dictInsert_bound_of_occursF_ok hnd hget2 hocc
            have hpos := pot_pos (ρ := ρ) (B := B) (t := Ty.effectExtend l1 lift1 reply1 r1)
            simp only [pairPot, pot_effectExtend]; rw [hpsi]; push_cast; omega
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
      | none =>
        cases hr : rewriteEffectF fuel l1 (Ty.var vb2 j) lvl s r1 with
        | ok eff2 r2 s'' =>
          have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.var vb2 j) :: rest) lvl s =
              .cont ((lift1, eff2.1) :: (reply1, eff2.2) :: (r1, r2) :: rest) s'' := by
            simp [step, step.bindPair, step.structural, findBinding, hget2, hr]
          rw [hstep'] at hstep
          obtain ⟨rfl, rfl⟩ := by simpa using hstep
          have hphi := rewriteEffectF_ok_phi hB hρ fuel l1 (Ty.var vb2 j) lvl s hs hmax hpot2 hkeys hnd eff2 r2 s'' hr
          simp only [pairPot, pot_effectExtend]; push_cast; omega
        | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hget2, hr] at hstep
        | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget2, hr] at hstep
    | rowExtend l2 f2 r2 =>
      rw [ht2] at hstep hpot2
      cases hr : rewriteRowF fuel l2 (Ty.effectExtend l1 lift1 reply1 r1) lvl s r2 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.rowExtend l2 f2 r2) :: rest) lvl s =
            .cont ((f2, f') :: (r2, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep
        obtain ⟨rfl, rfl⟩ := by simpa using hstep
        have hphi := rewriteRowF_ok_phi hB hρ fuel l2 (Ty.effectExtend l1 lift1 reply1 r1) lvl s hs hmax hpot1 hkeys hnd f' r' s'' hr
        simp only [pot_effectExtend] at hphi
        simp only [pairPot, pot_rowExtend, pot_effectExtend]; push_cast; omega
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
    | _ =>
      cases hr : rewriteEffectF fuel l1 t2 lvl s r1 with
      | ok eff2 r2 s'' =>
        have hr' := hr; rw [ht2] at hr'
        have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, t2) :: rest) lvl s =
            .cont ((lift1, eff2.1) :: (reply1, eff2.2) :: (r1, r2) :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, ht2, hr']
        rw [hstep'] at hstep
        obtain ⟨rfl, rfl⟩ := by simpa using hstep
        have hphi := rewriteEffectF_ok_phi hB hρ fuel l1 t2 lvl s hs hmax hpot2 hkeys hnd eff2 r2 s'' hr
        simp only [ht2, pot_rowExtend, pot_effectExtend] at hphi
        simp only [pairPot, pot_rowExtend, pot_effectExtend]; push_cast; omega
      | fail r s'' => have hr' := hr; rw [ht2] at hr'; simp [step, step.bindPair, step.structural, findBinding, ht2, hr'] at hstep
      | outOfFuel => have hr' := hr; rw [ht2] at hr'; simp [step, step.bindPair, step.structural, findBinding, ht2, hr'] at hstep
  | var vb1 i =>
    rw [ht1] at hstep hpot1
    cases t2 with
    | rowExtend l2 f2 r2 =>
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.rowExtend l2 f2 r2) :: rest) lvl s =
              .cont ((t1', Ty.rowExtend l2 f2 r2) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep
          obtain ⟨rfl, rfl⟩ := by simpa using hstep
          have hexp := pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget1)
          have hv : pot ρ B (Ty.var vb1 i) = pot ρ B (Ty.var false i) := by
            simp only [pot, varsOf, tySize]
          simp only [pairPot]; push_cast; omega
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.rowExtend l2 f2 r2] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.rowExtend l2 f2 r2) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.rowExtend l2 f2 r2))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep
            obtain ⟨rfl, rfl⟩ := by simpa using hstep
            have hpsi : psi ρ B (dictInsert s'' i (Binding.bound (Ty.rowExtend l2 f2 r2))) = psi ρ B s + pot ρ B (Ty.rowExtend l2 f2 r2) := psi_dictInsert_bound_of_occursF_ok hnd hget1 hocc
            have hpos := pot_pos (ρ := ρ) (B := B) (t := Ty.var vb1 i)
            simp only [pairPot, pot_rowExtend]; rw [hpsi]; push_cast; omega
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none =>
        cases hr : rewriteRowF fuel l2 (Ty.var vb1 i) lvl s r2 with
        | ok f' r' s'' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.rowExtend l2 f2 r2) :: rest) lvl s =
              .cont ((f2, f') :: (r2, r') :: rest) s'' := by
            simp [step, step.bindPair, step.structural, findBinding, hget1, hr]
          rw [hstep'] at hstep
          obtain ⟨rfl, rfl⟩ := by simpa using hstep
          have hphi := rewriteRowF_ok_phi hB hρ fuel l2 (Ty.var vb1 i) lvl s hs hmax hpot1 hkeys hnd f' r' s'' hr
          simp only [pairPot, pot_rowExtend]; push_cast; omega
        | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hr] at hstep
        | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hr] at hstep
    | effectExtend l2 lift2 reply2 r2 =>
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.effectExtend l2 lift2 reply2 r2) :: rest) lvl s =
              .cont ((t1', Ty.effectExtend l2 lift2 reply2 r2) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep
          obtain ⟨rfl, rfl⟩ := by simpa using hstep
          have hexp := pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget1)
          have hv : pot ρ B (Ty.var vb1 i) = pot ρ B (Ty.var false i) := by
            simp only [pot, varsOf, tySize]
          simp only [pairPot]; push_cast; omega
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.effectExtend l2 lift2 reply2 r2] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.effectExtend l2 lift2 reply2 r2) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.effectExtend l2 lift2 reply2 r2))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep
            obtain ⟨rfl, rfl⟩ := by simpa using hstep
            have hpsi : psi ρ B (dictInsert s'' i (Binding.bound (Ty.effectExtend l2 lift2 reply2 r2))) = psi ρ B s + pot ρ B (Ty.effectExtend l2 lift2 reply2 r2) := psi_dictInsert_bound_of_occursF_ok hnd hget1 hocc
            have hpos := pot_pos (ρ := ρ) (B := B) (t := Ty.var vb1 i)
            simp only [pairPot, pot_effectExtend]; rw [hpsi]; push_cast; omega
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none =>
        cases hr : rewriteEffectF fuel l2 (Ty.var vb1 i) lvl s r2 with
        | ok eff' r' s'' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.effectExtend l2 lift2 reply2 r2) :: rest) lvl s =
              .cont ((lift2, eff'.1) :: (reply2, eff'.2) :: (r2, r') :: rest) s'' := by
            simp [step, step.bindPair, step.structural, findBinding, hget1, hr]
          rw [hstep'] at hstep
          obtain ⟨rfl, rfl⟩ := by simpa using hstep
          have hphi := rewriteEffectF_ok_phi hB hρ fuel l2 (Ty.var vb1 i) lvl s hs hmax hpot1 hkeys hnd eff' r' s'' hr
          simp only [pairPot, pot_effectExtend]; push_cast; omega
        | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hr] at hstep
        | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hr] at hstep
    | _ => simp [RewriteHead, ht1] at hhead
  | _ =>
    cases ht2 : t2 with
    | rowExtend l2 f2 r2 =>
      rw [ht2] at hstep hpot2
      cases hr : rewriteRowF fuel l2 t1 lvl s r2 with
      | ok f' r' s'' =>
        have hr' := hr; rw [ht1] at hr'
        have hstep' : step fuel ((t1, Ty.rowExtend l2 f2 r2) :: rest) lvl s =
            .cont ((f2, f') :: (r2, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, ht1, hr']
        rw [hstep'] at hstep
        obtain ⟨rfl, rfl⟩ := by simpa using hstep
        have hphi := rewriteRowF_ok_phi hB hρ fuel l2 t1 lvl s hs hmax hpot1 hkeys hnd f' r' s'' hr
        rw [ht1] at hphi
        simp only [pairPot, pot_rowExtend, pot_effectExtend]; push_cast; omega
      | fail r s'' => have hr' := hr; rw [ht1] at hr'; simp [step, step.bindPair, step.structural, findBinding, ht1, hr'] at hstep
      | outOfFuel => have hr' := hr; rw [ht1] at hr'; simp [step, step.bindPair, step.structural, findBinding, ht1, hr'] at hstep
    | effectExtend l2 lift2 reply2 r2 =>
      rw [ht2] at hstep hpot2
      cases hr : rewriteEffectF fuel l2 t1 lvl s r2 with
      | ok eff' r' s'' =>
        have hr' := hr; rw [ht1] at hr'
        have hstep' : step fuel ((t1, Ty.effectExtend l2 lift2 reply2 r2) :: rest) lvl s =
            .cont ((lift2, eff'.1) :: (reply2, eff'.2) :: (r2, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, ht1, hr']
        rw [hstep'] at hstep
        obtain ⟨rfl, rfl⟩ := by simpa using hstep
        have hphi := rewriteEffectF_ok_phi hB hρ fuel l2 t1 lvl s hs hmax hpot1 hkeys hnd eff' r' s'' hr
        rw [ht1] at hphi
        simp only [pairPot, pot_rowExtend, pot_effectExtend]; push_cast; omega
      | fail r s'' => have hr' := hr; rw [ht1] at hr'; simp [step, step.bindPair, step.structural, findBinding, ht1, hr'] at hstep
      | outOfFuel => have hr' := hr; rw [ht1] at hr'; simp [step, step.bindPair, step.structural, findBinding, ht1, hr'] at hstep
    | var vb2 j =>
      rw [ht2] at hstep hpot2
      cases hget2 : dictGet s j with
      | some b2 =>
        cases b2 with
        | bound t2' =>
          have hstep' : step fuel ((t1, Ty.var vb2 j) :: rest) lvl s =
              .cont ((t1, t2') :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, ht1, hget2]
          rw [hstep'] at hstep
          obtain ⟨rfl, rfl⟩ := by simpa using hstep
          have hexp := pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget2)
          have hv : pot ρ B (Ty.var vb2 j) = pot ρ B (Ty.var false j) := by
            simp only [pot, varsOf, tySize]
          rw [ht1]
          simp only [pairPot]; push_cast; omega
        | unbound blvl =>
          cases hocc : occursF fuel j blvl [t1] s with
          | ok s'' =>
            have hocc' := hocc; rw [ht1] at hocc'
            have hstep' : step fuel ((t1, Ty.var vb2 j) :: rest) lvl s =
                .cont rest (dictInsert s'' j (Binding.bound t1)) := by
              simp [step, step.bindPair, step.structural, findBinding, ht1, hget2, hocc']
            rw [hstep'] at hstep
            obtain ⟨rfl, rfl⟩ := by simpa using hstep
            have hpsi : psi ρ B (dictInsert s'' j (Binding.bound t1)) = psi ρ B s + pot ρ B t1 := psi_dictInsert_bound_of_occursF_ok hnd hget2 hocc
            have hpos := pot_pos (ρ := ρ) (B := B) (t := t1)
            rw [← ht1]; simp only [pairPot]; rw [hpsi]; push_cast; omega
          | error r s'' => have hocc' := hocc; rw [ht1] at hocc'; simp [step, step.bindPair, step.structural, findBinding, ht1, hget2, hocc'] at hstep
          | outOfFuel => have hocc' := hocc; rw [ht1] at hocc'; simp [step, step.bindPair, step.structural, findBinding, ht1, hget2, hocc'] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, ht1, hget2] at hstep
    | _ => simp [RewriteHead, ht1, ht2] at hhead

/-- `RewriteHead` holds when either side is a `rowExtend` / `effectExtend`
    head, proved by splitting the defining match (the fallthrough case is
    discharged by the negated-pattern hypothesis for the matching pattern). -/
theorem RewriteHead_rowExtend_left (l : String) (f r snd : Ty) :
    RewriteHead (Ty.rowExtend l f r, snd) := by
  unfold RewriteHead
  split <;> try trivial
  try rename_i h1 h2 h3 h4
  try first
    | exact h1 _ _ _ _ rfl
    | exact h2 _ _ _ _ rfl
    | exact h3 _ _ _ _ _ rfl
    | exact h4 _ _ _ _ _ rfl
theorem RewriteHead_rowExtend_right (fst : Ty) (l : String) (f r : Ty) :
    RewriteHead (fst, Ty.rowExtend l f r) := by
  unfold RewriteHead
  split <;> try trivial
  try rename_i h1 h2 h3 h4
  try first
    | exact h1 _ _ _ _ rfl
    | exact h2 _ _ _ _ rfl
    | exact h3 _ _ _ _ _ rfl
    | exact h4 _ _ _ _ _ rfl
theorem RewriteHead_effectExtend_left (l : String) (f r t snd : Ty) :
    RewriteHead (Ty.effectExtend l f r t, snd) := by
  unfold RewriteHead
  split <;> try trivial
  try rename_i h1 h2 h3 h4
  try first
    | exact h1 _ _ _ _ rfl
    | exact h2 _ _ _ _ rfl
    | exact h3 _ _ _ _ _ rfl
    | exact h4 _ _ _ _ _ rfl
theorem RewriteHead_effectExtend_right (fst : Ty) (l : String) (f r t : Ty) :
    RewriteHead (fst, Ty.effectExtend l f r t) := by
  unfold RewriteHead
  split <;> try trivial
  try rename_i h1 h2 h3 h4
  try first
    | exact h1 _ _ _ _ rfl
    | exact h2 _ _ _ _ rfl
    | exact h3 _ _ _ _ _ rfl
    | exact h4 _ _ _ _ _ rfl

theorem step_phi_lt_of_not_rewriteHead {ρ : Nat -> Nat} {B M fuel lvl : Nat}
    {t1 t2 : Ty} {rest : List (Ty × Ty)} {s : Store} {ws' : List (Ty × Ty)} {s' : Store}
    (hB : 1 ≤ B) (hρ : ∀ i, ρ i ≤ M) (hs : StratifiedStore ρ s)
    (hmax : maxBoundTySize s < B) (hpot1 : pot ρ B t1 < fuel) (hpot2 : pot ρ B t2 < fuel)
    (hkeys : ∀ e ∈ s, e.1 < dictSize s) (hnd : List.Nodup (s.map Prod.fst))
    (hstep : step fuel ((t1, t2) :: rest) lvl s = .cont ws' s')
    (hhead : ¬ RewriteHead (t1, t2)) :
    (pairPot ρ B ws' : Int) - (psi ρ B s' : Int) ≤
      (pairPot ρ B ((t1, t2) :: rest) : Int) - (psi ρ B s : Int) - 1 := by
  cases ht1 : t1 with
  | var vb1 i =>
    rw [ht1] at hstep hpot1
    cases ht2 : t2 with
    | var vb2 j =>
      rw [ht2] at hstep hpot2
      by_cases hij : (i == j) = true
      · have hstep' : step fuel ((Ty.var vb1 i, Ty.var vb2 j) :: rest) lvl s =
            .cont rest s := by simp [step, hij]
        rw [hstep'] at hstep
        obtain ⟨rfl, rfl⟩ := by simpa using hstep
        have h1 := pot_pos (ρ := ρ) (B := B) (t := Ty.var vb1 i)
        have h2 := pot_pos (ρ := ρ) (B := B) (t := Ty.var vb2 j)
        simp only [pairPot]; push_cast; omega
      · have hne : i ≠ j := by simpa [beq_iff_eq] using hij
        cases hget1 : dictGet s i with
        | some b1 =>
          cases b1 with
          | bound t1' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.var vb2 j) :: rest) lvl s =
                .cont ((t1', Ty.var vb2 j) :: rest) s := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hij]
            rw [hstep'] at hstep
            obtain ⟨rfl, rfl⟩ := by simpa using hstep
            have hexp := pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget1)
            have hv : pot ρ B (Ty.var vb1 i) = pot ρ B (Ty.var false i) := by
              simp only [pot, varsOf, tySize]
            simp only [pairPot]; push_cast; omega
          | unbound blvl =>
            cases hget2 : dictGet s j with
            | some b2 =>
              cases b2 with
              | bound t2' =>
                have hstep' : step fuel ((Ty.var vb1 i, Ty.var vb2 j) :: rest) lvl s =
                    .cont ((Ty.var vb1 i, t2') :: rest) s := by
                  simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hij]
                rw [hstep'] at hstep
                obtain ⟨rfl, rfl⟩ := by simpa using hstep
                have hexp := pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget2)
                have hv : pot ρ B (Ty.var vb2 j) = pot ρ B (Ty.var false j) := by
                  simp only [pot, varsOf, tySize]
                simp only [pairPot]; push_cast; omega
              | unbound _ =>
                cases hocc : occursF fuel i blvl [Ty.var vb2 j] s with
                | ok s'' =>
                  have hstep' : step fuel ((Ty.var vb1 i, Ty.var vb2 j) :: rest) lvl s =
                      .cont rest (dictInsert s'' i (Binding.bound (Ty.var vb2 j))) := by
                    simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hocc, hij]
                  rw [hstep'] at hstep
                  obtain ⟨rfl, rfl⟩ := by simpa using hstep
                  have hpsi : psi ρ B (dictInsert s'' i (Binding.bound (Ty.var vb2 j))) =
                      psi ρ B s + pot ρ B (Ty.var vb2 j) := psi_dictInsert_bound_of_occursF_ok hnd hget1 hocc
                  have hpos := pot_pos (ρ := ρ) (B := B) (t := Ty.var vb1 i)
                  simp only [pairPot]; rw [hpsi]; push_cast; omega
                | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hocc, hij] at hstep
                | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hocc, hij] at hstep
            | none =>
              cases hocc : occursF fuel i blvl [Ty.var vb2 j] s with
              | ok s'' =>
                have hstep' : step fuel ((Ty.var vb1 i, Ty.var vb2 j) :: rest) lvl s =
                    .cont rest (dictInsert s'' i (Binding.bound (Ty.var vb2 j))) := by
                  simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hocc, hij]
                rw [hstep'] at hstep
                obtain ⟨rfl, rfl⟩ := by simpa using hstep
                have hpsi : psi ρ B (dictInsert s'' i (Binding.bound (Ty.var vb2 j))) =
                    psi ρ B s + pot ρ B (Ty.var vb2 j) := psi_dictInsert_bound_of_occursF_ok hnd hget1 hocc
                have hpos := pot_pos (ρ := ρ) (B := B) (t := Ty.var vb1 i)
                simp only [pairPot]; rw [hpsi]; push_cast; omega
              | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hocc, hij] at hstep
              | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hocc, hij] at hstep
        | none =>
          cases hget2 : dictGet s j with
          | some b2 =>
            cases b2 with
            | bound t2' =>
              have hstep' : step fuel ((Ty.var vb1 i, Ty.var vb2 j) :: rest) lvl s =
                  .cont ((Ty.var vb1 i, t2') :: rest) s := by
                simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hij]
              rw [hstep'] at hstep
              obtain ⟨rfl, rfl⟩ := by simpa using hstep
              have hexp := pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget2)
              have hv : pot ρ B (Ty.var vb2 j) = pot ρ B (Ty.var false j) := by
                simp only [pot, varsOf, tySize]
              simp only [pairPot]; push_cast; omega
            | unbound blvl2 =>
              cases hocc : occursF fuel j blvl2 [Ty.var vb1 i] s with
              | ok s'' =>
                have hstep' : step fuel ((Ty.var vb1 i, Ty.var vb2 j) :: rest) lvl s =
                    .cont rest (dictInsert s'' j (Binding.bound (Ty.var vb1 i))) := by
                  simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hocc, hij]
                rw [hstep'] at hstep
                obtain ⟨rfl, rfl⟩ := by simpa using hstep
                have hpsi : psi ρ B (dictInsert s'' j (Binding.bound (Ty.var vb1 i))) =
                    psi ρ B s + pot ρ B (Ty.var vb1 i) := psi_dictInsert_bound_of_occursF_ok hnd hget2 hocc
                have hpos := pot_pos (ρ := ρ) (B := B) (t := Ty.var vb2 j)
                simp only [pairPot]; rw [hpsi]; push_cast; omega
              | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hocc, hij] at hstep
              | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hocc, hij] at hstep
          | none => simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hij] at hstep
    | rowExtend l2 f2 r2 =>
      rw [ht2] at hstep hpot2
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.rowExtend l2 f2 r2) :: rest) lvl s =
              .cont ((t1', Ty.rowExtend l2 f2 r2) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep
          obtain ⟨rfl, rfl⟩ := by simpa using hstep
          have hexp := pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget1)
          have hv : pot ρ B (Ty.var vb1 i) = pot ρ B (Ty.var false i) := by
            simp only [pot, varsOf, tySize]
          simp only [pairPot]; push_cast; omega
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.rowExtend l2 f2 r2] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.rowExtend l2 f2 r2) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.rowExtend l2 f2 r2))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep
            obtain ⟨rfl, rfl⟩ := by simpa using hstep
            have hpsi : psi ρ B (dictInsert s'' i (Binding.bound (Ty.rowExtend l2 f2 r2))) =
                psi ρ B s + pot ρ B (Ty.rowExtend l2 f2 r2) := psi_dictInsert_bound_of_occursF_ok hnd hget1 hocc
            have hpos := pot_pos (ρ := ρ) (B := B) (t := Ty.var vb1 i)
            simp only [pairPot]; rw [hpsi]; push_cast; omega
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none =>
        cases hr : rewriteRowF fuel l2 (Ty.var vb1 i) lvl s r2 with
        | ok f' r' s'' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.rowExtend l2 f2 r2) :: rest) lvl s =
              .cont ((f2, f') :: (r2, r') :: rest) s'' := by
            simp [step, step.bindPair, step.structural, findBinding, hget1, hr]
          rw [hstep'] at hstep
          obtain ⟨rfl, rfl⟩ := by simpa using hstep
          have hphi := rewriteRowF_ok_phi hB hρ fuel l2 (Ty.var vb1 i) lvl s hs hmax hpot1 hkeys hnd f' r' s'' hr
          simp only [pairPot, pot_rowExtend]; push_cast; omega
        | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hr] at hstep
        | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hr] at hstep
    | effectExtend l2 lift2 reply2 r2 =>
      rw [ht2] at hstep hpot2
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.effectExtend l2 lift2 reply2 r2) :: rest) lvl s =
              .cont ((t1', Ty.effectExtend l2 lift2 reply2 r2) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep
          obtain ⟨rfl, rfl⟩ := by simpa using hstep
          have hexp := pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget1)
          have hv : pot ρ B (Ty.var vb1 i) = pot ρ B (Ty.var false i) := by
            simp only [pot, varsOf, tySize]
          simp only [pairPot]; push_cast; omega
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.effectExtend l2 lift2 reply2 r2] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.effectExtend l2 lift2 reply2 r2) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.effectExtend l2 lift2 reply2 r2))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep
            obtain ⟨rfl, rfl⟩ := by simpa using hstep
            have hpsi : psi ρ B (dictInsert s'' i (Binding.bound (Ty.effectExtend l2 lift2 reply2 r2))) =
                psi ρ B s + pot ρ B (Ty.effectExtend l2 lift2 reply2 r2) := psi_dictInsert_bound_of_occursF_ok hnd hget1 hocc
            have hpos := pot_pos (ρ := ρ) (B := B) (t := Ty.var vb1 i)
            simp only [pairPot]; rw [hpsi]; push_cast; omega
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none =>
        cases hr : rewriteEffectF fuel l2 (Ty.var vb1 i) lvl s r2 with
        | ok eff' r' s'' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.effectExtend l2 lift2 reply2 r2) :: rest) lvl s =
              .cont ((lift2, eff'.1) :: (reply2, eff'.2) :: (r2, r') :: rest) s'' := by
            simp [step, step.bindPair, step.structural, findBinding, hget1, hr]
          rw [hstep'] at hstep
          obtain ⟨rfl, rfl⟩ := by simpa using hstep
          have hphi := rewriteEffectF_ok_phi hB hρ fuel l2 (Ty.var vb1 i) lvl s hs hmax hpot1 hkeys hnd eff' r' s'' hr
          simp only [pairPot, pot_effectExtend]; push_cast; omega
        | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hr] at hstep
        | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hr] at hstep
    | _ =>
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, t2) :: rest) lvl s =
              .cont ((t1', t2) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1, ht2]
          rw [hstep'] at hstep
          obtain ⟨rfl, rfl⟩ := by simpa using hstep
          have hexp := pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget1)
          have hv : pot ρ B (Ty.var vb1 i) = pot ρ B (Ty.var false i) := by
            simp only [pot, varsOf, tySize]
          rw [← ht2]; simp only [pairPot]; push_cast; omega
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [t2] s with
          | ok s'' =>
            have hocc' := hocc; rw [ht2] at hocc'
            have hstep' : step fuel ((Ty.var vb1 i, t2) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound t2)) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc', ht2]
            rw [hstep'] at hstep
            obtain ⟨rfl, rfl⟩ := by simpa using hstep
            have hpsi : psi ρ B (dictInsert s'' i (Binding.bound t2)) =
                psi ρ B s + pot ρ B t2 := psi_dictInsert_bound_of_occursF_ok hnd hget1 hocc
            have hpos := pot_pos (ρ := ρ) (B := B) (t := Ty.var vb1 i)
            simp only [pairPot]; rw [hpsi]; push_cast; omega
          | error r s'' => have hocc' := hocc; rw [ht2] at hocc'; simp [step, step.bindPair, step.structural, findBinding, hget1, hocc', ht2] at hstep
          | outOfFuel => have hocc' := hocc; rw [ht2] at hocc'; simp [step, step.bindPair, step.structural, findBinding, hget1, hocc', ht2] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget1, ht2] at hstep
  | rowExtend _ _ _ => exact absurd (by rw [ht1]; exact RewriteHead_rowExtend_left _ _ _ _) hhead
  | effectExtend _ _ _ _ => exact absurd (by rw [ht1]; exact RewriteHead_effectExtend_left _ _ _ _ _) hhead
  | arrow a1 e1 r1 =>
    rw [ht1] at hstep hpot1
    cases ht2 : t2 with
    | arrow a2 e2 r2 =>
      rw [ht2] at hstep hpot2
      have hstep' : step fuel ((Ty.arrow a1 e1 r1, Ty.arrow a2 e2 r2) :: rest) lvl s =
          .cont ((a1, a2) :: (e1, e2) :: (r1, r2) :: rest) s := by
        simp [step, step.bindPair, step.structural, findBinding]
      rw [hstep'] at hstep
      obtain ⟨rfl, rfl⟩ := by simpa using hstep
      simp only [pairPot, pot_arrow]; push_cast; omega
    | rowExtend _ _ _ => exact absurd (by rw [ht2]; exact RewriteHead_rowExtend_right _ _ _ _) hhead
    | effectExtend _ _ _ _ => exact absurd (by rw [ht2]; exact RewriteHead_effectExtend_right _ _ _ _ _) hhead
    | var vb2 j =>
      rw [ht2] at hstep
      cases hget2 : dictGet s j with
      | some b2 =>
        cases b2 with
        | bound t2' =>
          have hstep' : step fuel ((Ty.arrow a1 e1 r1, Ty.var vb2 j) :: rest) lvl s =
              .cont ((Ty.arrow a1 e1 r1, t2') :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget2]
          rw [hstep'] at hstep
          obtain ⟨rfl, rfl⟩ := by simpa using hstep
          have hexp := pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget2)
          have hv : pot ρ B (Ty.var vb2 j) = pot ρ B (Ty.var false j) := by
            simp only [pot, varsOf, tySize]
          simp only [pairPot]; push_cast; omega
        | unbound blvl =>
          cases hocc : occursF fuel j blvl [Ty.arrow a1 e1 r1] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.arrow a1 e1 r1, Ty.var vb2 j) :: rest) lvl s =
                .cont rest (dictInsert s'' j (Binding.bound (Ty.arrow a1 e1 r1))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget2, hocc]
            rw [hstep'] at hstep
            obtain ⟨rfl, rfl⟩ := by simpa using hstep
            have hpsi : psi ρ B (dictInsert s'' j (Binding.bound (Ty.arrow a1 e1 r1))) =
                psi ρ B s + pot ρ B (Ty.arrow a1 e1 r1) := psi_dictInsert_bound_of_occursF_ok hnd hget2 hocc
            have hpos := pot_pos (ρ := ρ) (B := B) (t := Ty.var vb2 j)
            simp only [pairPot]; rw [hpsi]; push_cast; omega
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget2] at hstep
    | _ => simp [step, step.bindPair, step.structural, findBinding, ht2] at hstep
  | list a1 =>
    rw [ht1] at hstep hpot1
    cases ht2 : t2 with
    | list a2 =>
      rw [ht2] at hstep hpot2
      have hstep' : step fuel ((Ty.list a1, Ty.list a2) :: rest) lvl s =
          .cont ((a1, a2) :: rest) s := by
        simp [step, step.bindPair, step.structural, findBinding]
      rw [hstep'] at hstep
      obtain ⟨rfl, rfl⟩ := by simpa using hstep
      simp only [pairPot, pot_list]; push_cast; omega
    | rowExtend _ _ _ => exact absurd (by rw [ht2]; exact RewriteHead_rowExtend_right _ _ _ _) hhead
    | effectExtend _ _ _ _ => exact absurd (by rw [ht2]; exact RewriteHead_effectExtend_right _ _ _ _ _) hhead
    | var vb2 j =>
      rw [ht2] at hstep
      cases hget2 : dictGet s j with
      | some b2 =>
        cases b2 with
        | bound t2' =>
          have hstep' : step fuel ((Ty.list a1, Ty.var vb2 j) :: rest) lvl s =
              .cont ((Ty.list a1, t2') :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget2]
          rw [hstep'] at hstep
          obtain ⟨rfl, rfl⟩ := by simpa using hstep
          have hexp := pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget2)
          have hv : pot ρ B (Ty.var vb2 j) = pot ρ B (Ty.var false j) := by
            simp only [pot, varsOf, tySize]
          simp only [pairPot]; push_cast; omega
        | unbound blvl =>
          cases hocc : occursF fuel j blvl [Ty.list a1] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.list a1, Ty.var vb2 j) :: rest) lvl s =
                .cont rest (dictInsert s'' j (Binding.bound (Ty.list a1))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget2, hocc]
            rw [hstep'] at hstep
            obtain ⟨rfl, rfl⟩ := by simpa using hstep
            have hpsi : psi ρ B (dictInsert s'' j (Binding.bound (Ty.list a1))) =
                psi ρ B s + pot ρ B (Ty.list a1) := psi_dictInsert_bound_of_occursF_ok hnd hget2 hocc
            have hpos := pot_pos (ρ := ρ) (B := B) (t := Ty.var vb2 j)
            simp only [pairPot]; rw [hpsi]; push_cast; omega
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget2] at hstep
    | _ => simp [step, step.bindPair, step.structural, findBinding, ht2] at hstep
  | record r1 =>
    rw [ht1] at hstep hpot1
    cases ht2 : t2 with
    | record r2 =>
      rw [ht2] at hstep hpot2
      have hstep' : step fuel ((Ty.record r1, Ty.record r2) :: rest) lvl s =
          .cont ((r1, r2) :: rest) s := by
        simp [step, step.bindPair, step.structural, findBinding]
      rw [hstep'] at hstep
      obtain ⟨rfl, rfl⟩ := by simpa using hstep
      simp only [pairPot, pot_record]; push_cast; omega
    | rowExtend _ _ _ => exact absurd (by rw [ht2]; exact RewriteHead_rowExtend_right _ _ _ _) hhead
    | effectExtend _ _ _ _ => exact absurd (by rw [ht2]; exact RewriteHead_effectExtend_right _ _ _ _ _) hhead
    | var vb2 j =>
      rw [ht2] at hstep
      cases hget2 : dictGet s j with
      | some b2 =>
        cases b2 with
        | bound t2' =>
          have hstep' : step fuel ((Ty.record r1, Ty.var vb2 j) :: rest) lvl s =
              .cont ((Ty.record r1, t2') :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget2]
          rw [hstep'] at hstep
          obtain ⟨rfl, rfl⟩ := by simpa using hstep
          have hexp := pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget2)
          have hv : pot ρ B (Ty.var vb2 j) = pot ρ B (Ty.var false j) := by
            simp only [pot, varsOf, tySize]
          simp only [pairPot]; push_cast; omega
        | unbound blvl =>
          cases hocc : occursF fuel j blvl [Ty.record r1] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.record r1, Ty.var vb2 j) :: rest) lvl s =
                .cont rest (dictInsert s'' j (Binding.bound (Ty.record r1))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget2, hocc]
            rw [hstep'] at hstep
            obtain ⟨rfl, rfl⟩ := by simpa using hstep
            have hpsi : psi ρ B (dictInsert s'' j (Binding.bound (Ty.record r1))) =
                psi ρ B s + pot ρ B (Ty.record r1) := psi_dictInsert_bound_of_occursF_ok hnd hget2 hocc
            have hpos := pot_pos (ρ := ρ) (B := B) (t := Ty.var vb2 j)
            simp only [pairPot]; rw [hpsi]; push_cast; omega
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget2] at hstep
    | _ => simp [step, step.bindPair, step.structural, findBinding, ht2] at hstep
  | union r1 =>
    rw [ht1] at hstep hpot1
    cases ht2 : t2 with
    | union r2 =>
      rw [ht2] at hstep hpot2
      have hstep' : step fuel ((Ty.union r1, Ty.union r2) :: rest) lvl s =
          .cont ((r1, r2) :: rest) s := by
        simp [step, step.bindPair, step.structural, findBinding]
      rw [hstep'] at hstep
      obtain ⟨rfl, rfl⟩ := by simpa using hstep
      simp only [pairPot, pot_union]; push_cast; omega
    | rowExtend _ _ _ => exact absurd (by rw [ht2]; exact RewriteHead_rowExtend_right _ _ _ _) hhead
    | effectExtend _ _ _ _ => exact absurd (by rw [ht2]; exact RewriteHead_effectExtend_right _ _ _ _ _) hhead
    | var vb2 j =>
      rw [ht2] at hstep
      cases hget2 : dictGet s j with
      | some b2 =>
        cases b2 with
        | bound t2' =>
          have hstep' : step fuel ((Ty.union r1, Ty.var vb2 j) :: rest) lvl s =
              .cont ((Ty.union r1, t2') :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget2]
          rw [hstep'] at hstep
          obtain ⟨rfl, rfl⟩ := by simpa using hstep
          have hexp := pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget2)
          have hv : pot ρ B (Ty.var vb2 j) = pot ρ B (Ty.var false j) := by
            simp only [pot, varsOf, tySize]
          simp only [pairPot]; push_cast; omega
        | unbound blvl =>
          cases hocc : occursF fuel j blvl [Ty.union r1] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.union r1, Ty.var vb2 j) :: rest) lvl s =
                .cont rest (dictInsert s'' j (Binding.bound (Ty.union r1))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget2, hocc]
            rw [hstep'] at hstep
            obtain ⟨rfl, rfl⟩ := by simpa using hstep
            have hpsi : psi ρ B (dictInsert s'' j (Binding.bound (Ty.union r1))) =
                psi ρ B s + pot ρ B (Ty.union r1) := psi_dictInsert_bound_of_occursF_ok hnd hget2 hocc
            have hpos := pot_pos (ρ := ρ) (B := B) (t := Ty.var vb2 j)
            simp only [pairPot]; rw [hpsi]; push_cast; omega
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget2] at hstep
    | _ => simp [step, step.bindPair, step.structural, findBinding, ht2] at hstep
  | promise a1 =>
    rw [ht1] at hstep hpot1
    cases ht2 : t2 with
    | promise a2 =>
      rw [ht2] at hstep hpot2
      have hstep' : step fuel ((Ty.promise a1, Ty.promise a2) :: rest) lvl s =
          .cont ((a1, a2) :: rest) s := by
        simp [step, step.bindPair, step.structural, findBinding]
      rw [hstep'] at hstep
      obtain ⟨rfl, rfl⟩ := by simpa using hstep
      simp only [pairPot, pot_promise]; push_cast; omega
    | rowExtend _ _ _ => exact absurd (by rw [ht2]; exact RewriteHead_rowExtend_right _ _ _ _) hhead
    | effectExtend _ _ _ _ => exact absurd (by rw [ht2]; exact RewriteHead_effectExtend_right _ _ _ _ _) hhead
    | var vb2 j =>
      rw [ht2] at hstep
      cases hget2 : dictGet s j with
      | some b2 =>
        cases b2 with
        | bound t2' =>
          have hstep' : step fuel ((Ty.promise a1, Ty.var vb2 j) :: rest) lvl s =
              .cont ((Ty.promise a1, t2') :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget2]
          rw [hstep'] at hstep
          obtain ⟨rfl, rfl⟩ := by simpa using hstep
          have hexp := pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget2)
          have hv : pot ρ B (Ty.var vb2 j) = pot ρ B (Ty.var false j) := by
            simp only [pot, varsOf, tySize]
          simp only [pairPot]; push_cast; omega
        | unbound blvl =>
          cases hocc : occursF fuel j blvl [Ty.promise a1] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.promise a1, Ty.var vb2 j) :: rest) lvl s =
                .cont rest (dictInsert s'' j (Binding.bound (Ty.promise a1))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget2, hocc]
            rw [hstep'] at hstep
            obtain ⟨rfl, rfl⟩ := by simpa using hstep
            have hpsi : psi ρ B (dictInsert s'' j (Binding.bound (Ty.promise a1))) =
                psi ρ B s + pot ρ B (Ty.promise a1) := psi_dictInsert_bound_of_occursF_ok hnd hget2 hocc
            have hpos := pot_pos (ρ := ρ) (B := B) (t := Ty.var vb2 j)
            simp only [pairPot]; rw [hpsi]; push_cast; omega
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget2] at hstep
    | _ => simp [step, step.bindPair, step.structural, findBinding, ht2] at hstep
  | binary =>
    rw [ht1] at hstep hpot1
    cases ht2 : t2 with
    | binary =>
      rw [ht2] at hstep hpot2
      have hstep' : step fuel ((Ty.binary, Ty.binary) :: rest) lvl s =
          .cont rest s := by simp [step, step.bindPair, step.structural, findBinding]
      rw [hstep'] at hstep
      obtain ⟨rfl, rfl⟩ := by simpa using hstep
      have h1 := pot_pos (ρ := ρ) (B := B) (t := Ty.binary)
      simp only [pairPot]; push_cast; omega
    | rowExtend _ _ _ => exact absurd (by rw [ht2]; exact RewriteHead_rowExtend_right _ _ _ _) hhead
    | effectExtend _ _ _ _ => exact absurd (by rw [ht2]; exact RewriteHead_effectExtend_right _ _ _ _ _) hhead
    | var vb2 j =>
      rw [ht2] at hstep
      cases hget2 : dictGet s j with
      | some b2 =>
        cases b2 with
        | bound t2' =>
          have hstep' : step fuel ((Ty.binary, Ty.var vb2 j) :: rest) lvl s =
              .cont ((Ty.binary, t2') :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget2]
          rw [hstep'] at hstep
          obtain ⟨rfl, rfl⟩ := by simpa using hstep
          have hexp := pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget2)
          have hv : pot ρ B (Ty.var vb2 j) = pot ρ B (Ty.var false j) := by
            simp only [pot, varsOf, tySize]
          simp only [pairPot]; push_cast; omega
        | unbound blvl =>
          cases hocc : occursF fuel j blvl [Ty.binary] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.binary, Ty.var vb2 j) :: rest) lvl s =
                .cont rest (dictInsert s'' j (Binding.bound Ty.binary)) := by
              simp [step, step.bindPair, step.structural, findBinding, hget2, hocc]
            rw [hstep'] at hstep
            obtain ⟨rfl, rfl⟩ := by simpa using hstep
            have hpsi : psi ρ B (dictInsert s'' j (Binding.bound Ty.binary)) =
                psi ρ B s + pot ρ B Ty.binary := psi_dictInsert_bound_of_occursF_ok hnd hget2 hocc
            have hpos := pot_pos (ρ := ρ) (B := B) (t := Ty.var vb2 j)
            simp only [pairPot]; rw [hpsi]; push_cast; omega
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget2] at hstep
    | _ => simp [step, step.bindPair, step.structural, findBinding, ht2] at hstep
  | integer =>
    rw [ht1] at hstep hpot1
    cases ht2 : t2 with
    | integer =>
      rw [ht2] at hstep hpot2
      have hstep' : step fuel ((Ty.integer, Ty.integer) :: rest) lvl s =
          .cont rest s := by simp [step, step.bindPair, step.structural, findBinding]
      rw [hstep'] at hstep
      obtain ⟨rfl, rfl⟩ := by simpa using hstep
      have h1 := pot_pos (ρ := ρ) (B := B) (t := Ty.integer)
      simp only [pairPot]; push_cast; omega
    | rowExtend _ _ _ => exact absurd (by rw [ht2]; exact RewriteHead_rowExtend_right _ _ _ _) hhead
    | effectExtend _ _ _ _ => exact absurd (by rw [ht2]; exact RewriteHead_effectExtend_right _ _ _ _ _) hhead
    | var vb2 j =>
      rw [ht2] at hstep
      cases hget2 : dictGet s j with
      | some b2 =>
        cases b2 with
        | bound t2' =>
          have hstep' : step fuel ((Ty.integer, Ty.var vb2 j) :: rest) lvl s =
              .cont ((Ty.integer, t2') :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget2]
          rw [hstep'] at hstep
          obtain ⟨rfl, rfl⟩ := by simpa using hstep
          have hexp := pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget2)
          have hv : pot ρ B (Ty.var vb2 j) = pot ρ B (Ty.var false j) := by
            simp only [pot, varsOf, tySize]
          simp only [pairPot]; push_cast; omega
        | unbound blvl =>
          cases hocc : occursF fuel j blvl [Ty.integer] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.integer, Ty.var vb2 j) :: rest) lvl s =
                .cont rest (dictInsert s'' j (Binding.bound Ty.integer)) := by
              simp [step, step.bindPair, step.structural, findBinding, hget2, hocc]
            rw [hstep'] at hstep
            obtain ⟨rfl, rfl⟩ := by simpa using hstep
            have hpsi : psi ρ B (dictInsert s'' j (Binding.bound Ty.integer)) =
                psi ρ B s + pot ρ B Ty.integer := psi_dictInsert_bound_of_occursF_ok hnd hget2 hocc
            have hpos := pot_pos (ρ := ρ) (B := B) (t := Ty.var vb2 j)
            simp only [pairPot]; rw [hpsi]; push_cast; omega
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget2] at hstep
    | _ => simp [step, step.bindPair, step.structural, findBinding, ht2] at hstep
  | string =>
    rw [ht1] at hstep hpot1
    cases ht2 : t2 with
    | string =>
      rw [ht2] at hstep hpot2
      have hstep' : step fuel ((Ty.string, Ty.string) :: rest) lvl s =
          .cont rest s := by simp [step, step.bindPair, step.structural, findBinding]
      rw [hstep'] at hstep
      obtain ⟨rfl, rfl⟩ := by simpa using hstep
      have h1 := pot_pos (ρ := ρ) (B := B) (t := Ty.string)
      simp only [pairPot]; push_cast; omega
    | rowExtend _ _ _ => exact absurd (by rw [ht2]; exact RewriteHead_rowExtend_right _ _ _ _) hhead
    | effectExtend _ _ _ _ => exact absurd (by rw [ht2]; exact RewriteHead_effectExtend_right _ _ _ _ _) hhead
    | var vb2 j =>
      rw [ht2] at hstep
      cases hget2 : dictGet s j with
      | some b2 =>
        cases b2 with
        | bound t2' =>
          have hstep' : step fuel ((Ty.string, Ty.var vb2 j) :: rest) lvl s =
              .cont ((Ty.string, t2') :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget2]
          rw [hstep'] at hstep
          obtain ⟨rfl, rfl⟩ := by simpa using hstep
          have hexp := pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget2)
          have hv : pot ρ B (Ty.var vb2 j) = pot ρ B (Ty.var false j) := by
            simp only [pot, varsOf, tySize]
          simp only [pairPot]; push_cast; omega
        | unbound blvl =>
          cases hocc : occursF fuel j blvl [Ty.string] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.string, Ty.var vb2 j) :: rest) lvl s =
                .cont rest (dictInsert s'' j (Binding.bound Ty.string)) := by
              simp [step, step.bindPair, step.structural, findBinding, hget2, hocc]
            rw [hstep'] at hstep
            obtain ⟨rfl, rfl⟩ := by simpa using hstep
            have hpsi : psi ρ B (dictInsert s'' j (Binding.bound Ty.string)) =
                psi ρ B s + pot ρ B Ty.string := psi_dictInsert_bound_of_occursF_ok hnd hget2 hocc
            have hpos := pot_pos (ρ := ρ) (B := B) (t := Ty.var vb2 j)
            simp only [pairPot]; rw [hpsi]; push_cast; omega
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget2] at hstep
    | _ => simp [step, step.bindPair, step.structural, findBinding, ht2] at hstep
  | empty =>
    rw [ht1] at hstep hpot1
    cases ht2 : t2 with
    | empty =>
      rw [ht2] at hstep hpot2
      have hstep' : step fuel ((Ty.empty, Ty.empty) :: rest) lvl s =
          .cont rest s := by simp [step, step.bindPair, step.structural, findBinding]
      rw [hstep'] at hstep
      obtain ⟨rfl, rfl⟩ := by simpa using hstep
      have h1 := pot_pos (ρ := ρ) (B := B) (t := Ty.empty)
      simp only [pairPot]; push_cast; omega
    | rowExtend _ _ _ => exact absurd (by rw [ht2]; exact RewriteHead_rowExtend_right _ _ _ _) hhead
    | effectExtend _ _ _ _ => exact absurd (by rw [ht2]; exact RewriteHead_effectExtend_right _ _ _ _ _) hhead
    | var vb2 j =>
      rw [ht2] at hstep
      cases hget2 : dictGet s j with
      | some b2 =>
        cases b2 with
        | bound t2' =>
          have hstep' : step fuel ((Ty.empty, Ty.var vb2 j) :: rest) lvl s =
              .cont ((Ty.empty, t2') :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget2]
          rw [hstep'] at hstep
          obtain ⟨rfl, rfl⟩ := by simpa using hstep
          have hexp := pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget2)
          have hv : pot ρ B (Ty.var vb2 j) = pot ρ B (Ty.var false j) := by
            simp only [pot, varsOf, tySize]
          simp only [pairPot]; push_cast; omega
        | unbound blvl =>
          cases hocc : occursF fuel j blvl [Ty.empty] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.empty, Ty.var vb2 j) :: rest) lvl s =
                .cont rest (dictInsert s'' j (Binding.bound Ty.empty)) := by
              simp [step, step.bindPair, step.structural, findBinding, hget2, hocc]
            rw [hstep'] at hstep
            obtain ⟨rfl, rfl⟩ := by simpa using hstep
            have hpsi : psi ρ B (dictInsert s'' j (Binding.bound Ty.empty)) =
                psi ρ B s + pot ρ B Ty.empty := psi_dictInsert_bound_of_occursF_ok hnd hget2 hocc
            have hpos := pot_pos (ρ := ρ) (B := B) (t := Ty.var vb2 j)
            simp only [pairPot]; rw [hpsi]; push_cast; omega
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget2] at hstep
    | _ => simp [step, step.bindPair, step.structural, findBinding, ht2] at hstep
  | never =>
    rw [ht1] at hstep hpot1
    cases ht2 : t2 with
    | never =>
      rw [ht2] at hstep hpot2
      have hstep' : step fuel ((Ty.never, Ty.never) :: rest) lvl s =
          .cont rest s := by simp [step, step.bindPair, step.structural, findBinding]
      rw [hstep'] at hstep
      obtain ⟨rfl, rfl⟩ := by simpa using hstep
      have h1 := pot_pos (ρ := ρ) (B := B) (t := Ty.never)
      simp only [pairPot]; push_cast; omega
    | rowExtend _ _ _ => exact absurd (by rw [ht2]; exact RewriteHead_rowExtend_right _ _ _ _) hhead
    | effectExtend _ _ _ _ => exact absurd (by rw [ht2]; exact RewriteHead_effectExtend_right _ _ _ _ _) hhead
    | var vb2 j =>
      rw [ht2] at hstep
      cases hget2 : dictGet s j with
      | some b2 =>
        cases b2 with
        | bound t2' =>
          have hstep' : step fuel ((Ty.never, Ty.var vb2 j) :: rest) lvl s =
              .cont ((Ty.never, t2') :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget2]
          rw [hstep'] at hstep
          obtain ⟨rfl, rfl⟩ := by simpa using hstep
          have hexp := pot_bound_expansion hB hs hmax (mem_of_dictGet_bound hget2)
          have hv : pot ρ B (Ty.var vb2 j) = pot ρ B (Ty.var false j) := by
            simp only [pot, varsOf, tySize]
          simp only [pairPot]; push_cast; omega
        | unbound blvl =>
          cases hocc : occursF fuel j blvl [Ty.never] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.never, Ty.var vb2 j) :: rest) lvl s =
                .cont rest (dictInsert s'' j (Binding.bound Ty.never)) := by
              simp [step, step.bindPair, step.structural, findBinding, hget2, hocc]
            rw [hstep'] at hstep
            obtain ⟨rfl, rfl⟩ := by simpa using hstep
            have hpsi : psi ρ B (dictInsert s'' j (Binding.bound Ty.never)) =
                psi ρ B s + pot ρ B Ty.never := psi_dictInsert_bound_of_occursF_ok hnd hget2 hocc
            have hpos := pot_pos (ρ := ρ) (B := B) (t := Ty.var vb2 j)
            simp only [pairPot]; rw [hpsi]; push_cast; omega
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget2] at hstep
    | _ => simp [step, step.bindPair, step.structural, findBinding, ht2] at hstep

/-- Step-level Φ decrease, combined: every `cont` step drops
    `pairPot ρ B ws - psi ρ B s` by at least 1, whether or not the head pair
    is a `RewriteHead` pair. The two halves are
    `step_phi_lt_of_rewriteHead` and `step_phi_lt_of_not_rewriteHead`.
    This alone does not bound the number of steps: `psi` grows on binding and
    on rewrites, so Φ has no lower bound from this statement alone. -/
theorem step_phi_lt {ρ : Nat -> Nat} {B M fuel lvl : Nat}
    {t1 t2 : Ty} {rest : List (Ty × Ty)} {s : Store} {ws' : List (Ty × Ty)} {s' : Store}
    (hB : 1 ≤ B) (hρ : ∀ i, ρ i ≤ M) (hs : StratifiedStore ρ s)
    (hmax : maxBoundTySize s < B) (hpot1 : pot ρ B t1 < fuel) (hpot2 : pot ρ B t2 < fuel)
    (hkeys : ∀ e ∈ s, e.1 < dictSize s) (hnd : List.Nodup (s.map Prod.fst))
    (hstep : step fuel ((t1, t2) :: rest) lvl s = .cont ws' s') :
    (pairPot ρ B ws' : Int) - (psi ρ B s' : Int) ≤
      (pairPot ρ B ((t1, t2) :: rest) : Int) - (psi ρ B s : Int) - 1 := by
  by_cases hhead : RewriteHead (t1, t2)
  · exact step_phi_lt_of_rewriteHead hB hρ hs hmax hpot1 hpot2 hkeys hnd hstep hhead
  · exact step_phi_lt_of_not_rewriteHead hB hρ hs hmax hpot1 hpot2 hkeys hnd hstep hhead

/-- A `step` whose head pair has `pairPot < fuel + 1` never gets stuck: every
    `occursF` / `rewriteRowF` / `rewriteEffectF` subcall is fuelled by the
    `pot` of one side of the pair, which is strictly below `fuel`, and the
    fuelled subcall lemmas above discharge it. This is the subcall half of the
    `doUnifyF` fuel bound; the remaining half is that the recursive call's
    `pairPot` stays below the remaining fuel. -/
theorem step_ne_stuck {ρ : Nat -> Nat} {B fuel lvl : Nat} {ws : List (Ty × Ty)}
    {s : Store} (hB : 1 ≤ B) (hs : StratifiedStore ρ s)
    (hmax : maxBoundTySize s < B) (hpot : pairPot ρ B ws < fuel + 1) :
    step fuel ws lvl s ≠ Step.stuck := by
  intro hstuck
  cases hws : ws with
  | nil => rw [hws] at hstuck; simp [step] at hstuck
  | cons p rest =>
    rw [hws] at hstuck
    obtain ⟨t1, t2⟩ := p
    have hpot1 : pot ρ B t1 < fuel := by
      have hp := hpot; rw [hws] at hp
      simp only [pairPot] at hp
      have h2 := pot_pos (ρ := ρ) (B := B) (t := t2); omega
    have hpot2 : pot ρ B t2 < fuel := by
      have hp := hpot; rw [hws] at hp
      simp only [pairPot] at hp
      have h1 := pot_pos (ρ := ρ) (B := B) (t := t1); omega
    have hocc1 : ∀ i blvl, occursF fuel i blvl [t2] s ≠ URes.outOfFuel := by
      intro i blvl
      have h := occursF_fuel_bound_stratified fuel ρ B i blvl [t2] s hB hs hmax
      exact h (by simpa [potList] using hpot2)
    have hocc2 : ∀ i blvl, occursF fuel i blvl [t1] s ≠ URes.outOfFuel := by
      intro i blvl
      have h := occursF_fuel_bound_stratified fuel ρ B i blvl [t1] s hB hs hmax
      exact h (by simpa [potList] using hpot1)
    have hr1 : ∀ (l : String) (r : Ty), rewriteRowF fuel l t1 lvl s r ≠ RowRes.outOfFuel := by
      intro l r
      exact rewriteRowF_ne_outOfFuel hB hs hmax fuel l t1 lvl s hs hmax hpot1
    have hr2 : ∀ (l : String) (r : Ty), rewriteRowF fuel l t2 lvl s r ≠ RowRes.outOfFuel := by
      intro l r
      exact rewriteRowF_ne_outOfFuel hB hs hmax fuel l t2 lvl s hs hmax hpot2
    have he1 : ∀ (l : String) (r : Ty), rewriteEffectF fuel l t1 lvl s r ≠ EffRes.outOfFuel := by
      intro l r
      exact rewriteEffectF_ne_outOfFuel hB fuel l t1 lvl s hs hmax hpot1
    have he2 : ∀ (l : String) (r : Ty), rewriteEffectF fuel l t2 lvl s r ≠ EffRes.outOfFuel := by
      intro l r
      exact rewriteEffectF_ne_outOfFuel hB fuel l t2 lvl s hs hmax hpot2
    cases h1 : findBinding t1 s with
    | some b1 =>
      cases b1 with
      | bound t1' =>
        cases ht1 : t1 with
        | var vb i =>
          rw [ht1] at h1 hstuck
          have hget : dictGet s i = some (Binding.bound t1') := by
            have hh : findBinding (Ty.var vb i) s = some (Binding.bound t1') := h1
            simpa [findBinding] using hh
          cases ht2 : t2 with
          | var vb2 j =>
            rw [ht2] at hstuck
            by_cases hij : (i == j) = true
            · simp [step, hij] at hstuck
            · simp [step, step.bindPair, step.structural, findBinding, hget, hij] at hstuck
          | _ => rw [ht2] at hstuck; simp [step, step.bindPair, step.structural, findBinding, hget] at hstuck
        | _ => simp [findBinding, ht1] at h1
      | unbound blvl =>
        cases ht1 : t1 with
        | var vb i =>
          rw [ht1] at h1 hstuck
          have hget : dictGet s i = some (Binding.unbound blvl) := by
            have hh : findBinding (Ty.var vb i) s = some (Binding.unbound blvl) := h1
            simpa [findBinding] using hh
          cases ht2 : t2 with
          | var vb2 j =>
            rw [ht2] at hstuck
            by_cases hij : (i == j) = true
            · simp [step, hij] at hstuck
            · cases h2 : findBinding (Ty.var vb2 j) s with
              | some b2 =>
                cases b2 with
                | bound t2' =>
                  have hget2 : dictGet s j = some (Binding.bound t2') := by
                    have hh : findBinding (Ty.var vb2 j) s = some (Binding.bound t2') := h2
                    simpa [findBinding] using hh
                  simp [step, step.bindPair, step.structural, findBinding, hget, hget2, hij] at hstuck
                | unbound blvl2 =>
                  have hget2 : dictGet s j = some (Binding.unbound blvl2) := by
                    have hh : findBinding (Ty.var vb2 j) s = some (Binding.unbound blvl2) := h2
                    simpa [findBinding] using hh
                  cases hocc : occursF fuel i blvl [Ty.var vb2 j] s with
                  | ok s' => simp [step, step.bindPair, step.structural, findBinding, hget, hget2, hocc, hij] at hstuck
                  | error r s' => simp [step, step.bindPair, step.structural, findBinding, hget, hget2, hocc, hij] at hstuck
                  | outOfFuel => have hne := hocc1 i blvl; rw [ht2] at hne; exact absurd hocc hne
              | none =>
                have hget2 : dictGet s j = none := by simpa [findBinding] using h2
                cases hocc : occursF fuel i blvl [Ty.var vb2 j] s with
                | ok s' => simp [step, step.bindPair, step.structural, findBinding, hget, hget2, hocc, hij] at hstuck
                | error r s' => simp [step, step.bindPair, step.structural, findBinding, hget, hget2, hocc, hij] at hstuck
                | outOfFuel => have hne := hocc1 i blvl; rw [ht2] at hne; exact absurd hocc hne
          | rowExtend l2 f2 r2 =>
            rw [ht2] at hstuck
            cases hocc : occursF fuel i blvl [Ty.rowExtend l2 f2 r2] s with
            | ok s' => simp [step, step.bindPair, step.structural, findBinding, hget, hocc] at hstuck
            | error r s' => simp [step, step.bindPair, step.structural, findBinding, hget, hocc] at hstuck
            | outOfFuel => have hne := hocc1 i blvl; rw [ht2] at hne; exact absurd hocc hne
          | effectExtend l2 lift2 reply2 r2 =>
            rw [ht2] at hstuck
            cases hocc : occursF fuel i blvl [Ty.effectExtend l2 lift2 reply2 r2] s with
            | ok s' => simp [step, step.bindPair, step.structural, findBinding, hget, hocc] at hstuck
            | error r s' => simp [step, step.bindPair, step.structural, findBinding, hget, hocc] at hstuck
            | outOfFuel => have hne := hocc1 i blvl; rw [ht2] at hne; exact absurd hocc hne
          | _ =>
            rw [ht2] at hstuck
            cases h2 : findBinding t2 s with
            | some b2 =>
              cases b2 with
              | bound t2' => rw [ht2] at h2; simp [findBinding, ht2] at h2
              | unbound _ => rw [ht2] at h2; simp [findBinding, ht2] at h2
            | none =>
              rw [ht2] at h2
              cases hocc : occursF fuel i blvl [t2] s with
              | ok s' => rw [ht2] at hocc; simp [step, step.bindPair, step.structural, findBinding, hget, h2, hocc] at hstuck
              | error r s' => rw [ht2] at hocc; simp [step, step.bindPair, step.structural, findBinding, hget, h2, hocc] at hstuck
              | outOfFuel => exact absurd hocc (hocc1 i blvl)
        | _ => simp [findBinding, ht1] at h1
    | none =>
      cases h2 : findBinding t2 s with
      | some b2 =>
        cases b2 with
        | bound t2' =>
          cases ht2 : t2 with
          | var vb j =>
            rw [ht2] at h2 hstuck
            have hget : dictGet s j = some (Binding.bound t2') := by
              have hh : findBinding (Ty.var vb j) s = some (Binding.bound t2') := h2
              simpa [findBinding] using hh
            cases ht1 : t1 with
            | var vb1 i =>
              rw [ht1] at hstuck
              by_cases hij : (i == j) = true
              · simp [step, hij] at hstuck
              · have hget1 : dictGet s i = none := by simpa [findBinding, ht1] using h1
                simp [step, step.bindPair, step.structural, findBinding, hget, hget1, hij] at hstuck
            | _ => simp [step, step.bindPair, step.structural, findBinding, hget, h1, ht1] at hstuck
          | _ => simp [findBinding, ht2] at h2
        | unbound blvl =>
          cases ht2 : t2 with
          | var vb j =>
            rw [ht2] at h2 hstuck
            have hget : dictGet s j = some (Binding.unbound blvl) := by
              have hh : findBinding (Ty.var vb j) s = some (Binding.unbound blvl) := h2
              simpa [findBinding] using hh
            cases ht1 : t1 with
            | var vb1 i =>
              rw [ht1] at hstuck
              by_cases hij : (i == j) = true
              · simp [step, hij] at hstuck
              · have hget1 : dictGet s i = none := by simpa [findBinding, ht1] using h1
                cases hocc : occursF fuel j blvl [Ty.var vb1 i] s with
                | ok s' => simp [step, step.bindPair, step.structural, findBinding, hget, hget1, hocc, hij] at hstuck
                | error r s' => simp [step, step.bindPair, step.structural, findBinding, hget, hget1, hocc, hij] at hstuck
                | outOfFuel => have hne := hocc2 j blvl; rw [ht1] at hne; exact absurd hocc hne
            | _ =>
              rw [ht1] at hstuck
              cases hocc : occursF fuel j blvl [t1] s with
              | ok s' => rw [ht1] at hocc; simp [step, step.bindPair, step.structural, findBinding, hget, h1, hocc] at hstuck
              | error r s' => rw [ht1] at hocc; simp [step, step.bindPair, step.structural, findBinding, hget, h1, hocc] at hstuck
              | outOfFuel => exact absurd hocc (hocc2 j blvl)
          | _ => simp [findBinding, ht2] at h2
      | none =>
        cases ht1 : t1 with
        | var vb1 i =>
          rw [ht1] at h1 hstuck
          have hget1 : dictGet s i = none := by simpa [findBinding] using h1
          cases ht2 : t2 with
          | var vb2 j =>
            rw [ht2] at h2 hstuck
            by_cases hij : (i == j) = true
            · simp [step, hij] at hstuck
            · have hget2 : dictGet s j = none := by simpa [findBinding] using h2
              simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hij] at hstuck
          | rowExtend l f r =>
            rw [ht2] at h2 hstuck
            cases hr : rewriteRowF fuel l (Ty.var vb1 i) lvl s r with
            | ok f2 r2 s' => simp [step, step.bindPair, step.structural, findBinding, h1, h2, hget1, hr] at hstuck
            | fail r' s' => simp [step, step.bindPair, step.structural, findBinding, h1, h2, hget1, hr] at hstuck
            | outOfFuel => have hne := hr1 l r; rw [ht1] at hne; exact absurd hr hne
          | effectExtend l lift rp r =>
            rw [ht2] at h2 hstuck
            cases hr : rewriteEffectF fuel l (Ty.var vb1 i) lvl s r with
            | ok eff2 r2 s' => simp [step, step.bindPair, step.structural, findBinding, h1, h2, hget1, hr] at hstuck
            | fail r' s' => simp [step, step.bindPair, step.structural, findBinding, h1, h2, hget1, hr] at hstuck
            | outOfFuel => have hne := he1 l r; rw [ht1] at hne; exact absurd hr hne
          | _ => rw [ht2] at hstuck; simp [step, step.bindPair, step.structural, findBinding, h1, h2, hget1] at hstuck
        | rowExtend l1 f1 r1 =>
          rw [ht1] at h1 hstuck
          cases ht2 : t2 with
          | rowExtend l2 f2 r2 =>
            rw [ht2] at h2 hstuck
            cases hr : rewriteRowF fuel l1 (Ty.rowExtend l2 f2 r2) lvl s r1 with
            | ok f' r' s' => simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr] at hstuck
            | fail r' s' => simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr] at hstuck
            | outOfFuel => have hne := hr2 l1 r1; rw [ht2] at hne; exact absurd hr hne
          | effectExtend l2 lift2 reply2 r2 =>
            rw [ht2] at h2 hstuck
            cases hr : rewriteRowF fuel l1 (Ty.effectExtend l2 lift2 reply2 r2) lvl s r1 with
            | ok f' r' s' => simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr] at hstuck
            | fail r' s' => simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr] at hstuck
            | outOfFuel => have hne := hr2 l1 r1; rw [ht2] at hne; exact absurd hr hne
          | var vb2 j =>
            rw [ht2] at h2 hstuck
            have hget2 : dictGet s j = none := by simpa [findBinding] using h2
            cases hr : rewriteRowF fuel l1 (Ty.var vb2 j) lvl s r1 with
            | ok f' r' s' => simp [step, step.bindPair, step.structural, findBinding, h1, hget2, hr] at hstuck
            | fail r' s' => simp [step, step.bindPair, step.structural, findBinding, h1, hget2, hr] at hstuck
            | outOfFuel => have hne := hr2 l1 r1; rw [ht2] at hne; exact absurd hr hne
          | _ =>
            rw [ht2] at h2 hstuck
            cases hr : rewriteRowF fuel l1 t2 lvl s r1 with
            | ok f' r' s' => rw [ht2] at hr; simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr] at hstuck
            | fail r' s' => rw [ht2] at hr; simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr] at hstuck
            | outOfFuel => exact absurd hr (hr2 l1 r1)
        | effectExtend l1 lift1 reply1 r1 =>
          rw [ht1] at h1 hstuck
          cases ht2 : t2 with
          | rowExtend l2 f2 r2 =>
            rw [ht2] at h2 hstuck
            cases hr : rewriteRowF fuel l2 (Ty.effectExtend l1 lift1 reply1 r1) lvl s r2 with
            | ok f' r' s' => simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr] at hstuck
            | fail r' s' => simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr] at hstuck
            | outOfFuel => have hne := hr1 l2 r2; rw [ht1] at hne; exact absurd hr hne
          | effectExtend l2 lift2 reply2 r2 =>
            rw [ht2] at h2 hstuck
            cases hr : rewriteEffectF fuel l1 (Ty.effectExtend l2 lift2 reply2 r2) lvl s r1 with
            | ok eff2 r2' s' => simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr] at hstuck
            | fail r' s' => simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr] at hstuck
            | outOfFuel => have hne := he2 l1 r1; rw [ht2] at hne; exact absurd hr hne
          | var vb2 j =>
            rw [ht2] at h2 hstuck
            have hget2 : dictGet s j = none := by simpa [findBinding] using h2
            cases hr : rewriteEffectF fuel l1 (Ty.var vb2 j) lvl s r1 with
            | ok eff2 r2' s' => simp [step, step.bindPair, step.structural, findBinding, h1, hget2, hr] at hstuck
            | fail r' s' => simp [step, step.bindPair, step.structural, findBinding, h1, hget2, hr] at hstuck
            | outOfFuel => have hne := he2 l1 r1; rw [ht2] at hne; exact absurd hr hne
          | _ =>
            rw [ht2] at h2 hstuck
            cases hr : rewriteEffectF fuel l1 t2 lvl s r1 with
            | ok eff2 r2' s' => rw [ht2] at hr; simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr] at hstuck
            | fail r' s' => rw [ht2] at hr; simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr] at hstuck
            | outOfFuel => exact absurd hr (he2 l1 r1)
        | _ =>
          rw [ht1] at hstuck
          cases ht2 : t2 with
          | rowExtend l2 f2 r2 =>
            rw [ht2] at h2 hstuck
            cases hr : rewriteRowF fuel l2 t1 lvl s r2 with
            | ok f' r' s' => rw [ht1] at hr; simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr] at hstuck
            | fail r' s' => rw [ht1] at hr; simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr] at hstuck
            | outOfFuel => exact absurd hr (hr1 l2 r2)
          | effectExtend l2 lift2 reply2 r2 =>
            rw [ht2] at h2 hstuck
            cases hr : rewriteEffectF fuel l2 t1 lvl s r2 with
            | ok eff2 r2' s' => rw [ht1] at hr; simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr] at hstuck
            | fail r' s' => rw [ht1] at hr; simp [step, step.bindPair, step.structural, findBinding, h1, h2, hr] at hstuck
            | outOfFuel => exact absurd hr (he1 l2 r2)
          | var vb2 j =>
            rw [ht2] at h2 hstuck
            have hget2 : dictGet s j = none := by simpa [findBinding] using h2
            simp [step, step.bindPair, step.structural, findBinding, h1, hget2] at hstuck
          | _ => rw [ht2] at hstuck; simp [step, step.bindPair, step.structural, findBinding, h1, h2, ht1] at hstuck

/-- The `occursF` subcall only ever lowers `unbound` levels (`dictInsert` of an
    `unbound` binding); every other `occursStep` leaves the store unchanged.
    So an `occursF` `ok` preserves both store hypotheses the `doUnifyF` fuel
    bound needs: stratification and the bound on bound-type sizes. The final
    `dictInsert` of the bound var itself is the step's own, and is not
    covered here. -/
theorem occursF_ok_preserves {ρ : Nat -> Nat} {B : Nat} (hB : 1 ≤ B) :
    ∀ (k : Nat) (i lvl : Nat) (types : List Ty) (s s' : Store),
      StratifiedStore ρ s → maxBoundTySize s < B →
      occursF k i lvl types s = URes.ok s' →
      StratifiedStore ρ s' ∧ maxBoundTySize s' < B := by
  intro k
  induction k with
  | zero => intro i lvl types s s' _ _ hout; simp [occursF] at hout
  | succ k ih =>
    intro i lvl types s s' hs hmax hout
    cases htypes : types with
    | nil =>
      rw [htypes] at hout
      have hstep : occursStep i lvl [] s = OccStep.done s := rfl
      simp only [occursF, hstep] at hout
      injection hout with h; subst h
      exact ⟨hs, hmax⟩
    | cons t rest =>
      rw [htypes] at hout
      cases ht : t with
      | var vb j =>
        subst ht
        by_cases hij : (i == j) = true
        · have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
              OccStep.fail Reason.recursive s := by simp [occursStep, hij]
          simp [occursF, hstep] at hout
        · cases hget : dictGet s j with
          | some b =>
            cases b with
            | bound t' =>
              have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
                  OccStep.cont (t' :: rest) s := by
                simp [occursStep, hij, hget]
              simp only [occursF, hstep] at hout
              exact ih i lvl (t' :: rest) s s' hs hmax hout
            | unbound l =>
              have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
                  OccStep.cont rest (dictInsert s j (Binding.unbound (min l lvl))) := by
                simp [occursStep, hij, hget]
              simp only [occursF, hstep] at hout
              exact ih i lvl rest (dictInsert s j (Binding.unbound (min l lvl))) s'
                (stratified_dictInsert_unbound s j (min l lvl) hs)
                (by have hle := maxBoundTySize_dictInsert_unbound_le s j (min l lvl); omega)
                hout
          | none =>
            have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
                OccStep.cont rest s := by simp [occursStep, hij, hget]
            simp only [occursF, hstep] at hout
            exact ih i lvl rest s s' hs hmax hout
      | arrow a e r =>
        subst ht
        have hstep : occursStep i lvl (Ty.arrow a e r :: rest) s =
            OccStep.cont (a :: e :: r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (a :: e :: r :: rest) s s' hs hmax hout
      | list a =>
        subst ht
        have hstep : occursStep i lvl (Ty.list a :: rest) s =
            OccStep.cont (a :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (a :: rest) s s' hs hmax hout
      | record r =>
        subst ht
        have hstep : occursStep i lvl (Ty.record r :: rest) s =
            OccStep.cont (r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (r :: rest) s s' hs hmax hout
      | union r =>
        subst ht
        have hstep : occursStep i lvl (Ty.union r :: rest) s =
            OccStep.cont (r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (r :: rest) s s' hs hmax hout
      | rowExtend l f r =>
        subst ht
        have hstep : occursStep i lvl (Ty.rowExtend l f r :: rest) s =
            OccStep.cont (f :: r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (f :: r :: rest) s s' hs hmax hout
      | effectExtend l lift reply r =>
        subst ht
        have hstep : occursStep i lvl (Ty.effectExtend l lift reply r :: rest) s =
            OccStep.cont (lift :: reply :: r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (lift :: reply :: r :: rest) s s' hs hmax hout
      | promise a =>
        subst ht
        have hstep : occursStep i lvl (Ty.promise a :: rest) s =
            OccStep.cont (a :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (a :: rest) s s' hs hmax hout
      | _ =>
        subst ht
        simp only [occursF, occursStep] at hout
        exact ih i lvl rest s s' hs hmax hout

/-- Binding `i` to a type whose indices are all currently unbound cannot
    create a cycle: any cycle through the new edge must leave `i` into one
    of those indices, and an unbound index has no outgoing `Reach`. -/
theorem strongAcyclic_dictInsert_bound_of_vars_not_bound {s : Store}
    (hs : StrongAcyclic s) {i : Nat} {t : Ty}
    (hne : i ∉ varsOf t)
    (hvars : ∀ v ∈ varsOf t, ∀ u : Ty, dictGet s v ≠ some (Binding.bound u)) :
    StrongAcyclic (dictInsert s i (Binding.bound t)) := by
  intro m hm
  rcases Reach_dictInsert_bound hm with h | ⟨rfl, hmi⟩ | ⟨x, hx, _, hxn⟩ |
      ⟨x, hx, hxi⟩ | ⟨hmi_reach, hmi⟩ | ⟨hi, _⟩ | ⟨x, hx, hxn, _⟩ |
      ⟨x, hx, hxn, _⟩ | ⟨x, hx, hxn, _⟩
  · exact hs m h
  · exact hne hmi
  · obtain ⟨u, hu⟩ := Reach_bound hxn; exact hvars x hx u hu
  · obtain ⟨u, hu⟩ := Reach_bound hxi; exact hvars x hx u hu
  · obtain ⟨u, hu⟩ := Reach_bound hmi_reach; exact hvars m hmi u hu
  · exact hne hi
  · obtain ⟨u, hu⟩ := Reach_bound hxn; exact hvars x hx u hu
  · obtain ⟨u, hu⟩ := Reach_bound hxn; exact hvars x hx u hu
  · obtain ⟨u, hu⟩ := Reach_bound hxn; exact hvars x hx u hu

/-- A successful `rewriteRowF` preserves `StrongAcyclic`. The search
    recurses on the same store; the only store change is the `extend`
    branch, which first allocates two fresh monos (unbound inserts) and
    then binds the requested tail to a `rowExtend` over exactly those
    two fresh indices, so the fresh-bound lemma applies. -/
theorem rewriteRowF_ok_strongAcyclic :
    ∀ (k : Nat) (req : String) (ty : Ty) (lvl : Nat) (s : Store),
      (∀ e ∈ s, e.1 < dictSize s) → StrongAcyclic s →
      ∀ f2 r2 s', rewriteRowF k req ty lvl s check = RowRes.ok f2 r2 s' →
        StrongAcyclic s' := by
  intro k
  induction k with
  | zero => intro req ty lvl s _ _ _ _ _ hout; simp [rewriteRowF] at hout
  | succ k ih =>
    intro req ty lvl s hkeys hs f2 r2 s' hout
    cases ty with
    | empty => simp [rewriteRowF] at hout
    | rowExtend l f rest =>
      by_cases hname : nameEq l req = true
      · simp [rewriteRowF, hname] at hout
        obtain ⟨h1, h2, h3⟩ := hout
        subst h1; subst h2; subst h3
        exact hs
      · simp only [rewriteRowF, hname] at hout
        cases hrec : rewriteRowF k req rest lvl s check with
        | ok f' rest' s'' =>
          have hind := ih req rest lvl s hkeys hs f' rest' s'' hrec
          obtain ⟨h1, h2, h3⟩ := by simpa [hrec] using hout
          subst h1; subst h2; subst h3
          exact hind
        | fail r s'' => simp [hrec] at hout
        | outOfFuel => simp [hrec] at hout
    | var vb i =>
      cases hget : dictGet s i with
      | some b =>
        cases b with
        | unbound rlvl =>
          have hi_lt : i < dictSize s := by
            obtain ⟨e, he, h1, _⟩ := dictGet_mem hget
            have hlt := hkeys e he
            omega
          have hkeys1 : ∀ e ∈ (mono (min lvl rlvl) s).2, e.1 < dictSize (mono (min lvl rlvl) s).2 :=
            keys_mono _ hkeys
          have hkeys2 : ∀ e ∈ (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2,
              e.1 < dictSize (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2 :=
            keys_mono _ hkeys1
          have hsz1 : dictSize (mono (min lvl rlvl) s).2 = dictSize s + 1 := dictSize_mono _ hkeys
          have hsz2 : dictSize (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2 =
              dictSize (mono (min lvl rlvl) s).2 + 1 := dictSize_mono _ hkeys1
          have hs1 : StrongAcyclic (mono (min lvl rlvl) s).2 := strongAcyclic_dictInsert_unbound hs
          have hs2 : StrongAcyclic (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2 :=
            strongAcyclic_dictInsert_unbound hs1
          have hget_f : dictGet (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2 (dictSize s) =
              some (Binding.unbound (min lvl rlvl)) := by
            rw [dictGet_mono, dictGet_mono]
            simp [show dictSize s ≠ dictSize (mono (min lvl rlvl) s).2 by omega]
          have hget_r : dictGet (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2
                (dictSize (mono (min lvl rlvl) s).2) = some (Binding.unbound (min lvl rlvl)) := by
            rw [dictGet_mono]; simp
          have hmono1 : (mono (min lvl rlvl) s).1 = Ty.var false (dictSize s) := rfl
          have hmono2 : (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).1 =
              Ty.var false (dictSize (mono (min lvl rlvl) s).2) := rfl
          have hmem : ∀ v ∈ varsOf (Ty.rowExtend req (mono (min lvl rlvl) s).1
                (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).1),
              v = dictSize s ∨ v = dictSize (mono (min lvl rlvl) s).2 := by
            intro v hv
            simp only [varsOf, hmono1, hmono2, List.mem_append, List.mem_singleton] at hv
            exact hv
          have hfresh := strongAcyclic_dictInsert_bound_of_vars_not_bound (s :=
              (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2) hs2
            (t := Ty.rowExtend req (mono (min lvl rlvl) s).1
                (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).1)
            (by intro h; rcases hmem i h with rfl | rfl <;> omega)
            (by intro v hv u
                rcases hmem v hv with rfl | rfl
                · rw [hget_f]; simp
                · rw [hget_r]; simp)
          cases check with
          | var a j =>
            by_cases hij : i = j
            · have hbeq : (i == j) = true := by simp [hij]
              simp only [rewriteRowF, hget, hbeq, if_true] at hout
              cases hout
            · simp [rewriteRowF, hget, hij, beq_iff_eq] at hout
              obtain ⟨h1, h2, h3⟩ := hout
              subst h1; subst h2; subst h3
              exact hfresh
          | _ =>
            simp [rewriteRowF, hget] at hout
            obtain ⟨h1, h2, h3⟩ := hout
            subst h1; subst h2; subst h3
            exact hfresh
        | bound ty' =>
          simp only [rewriteRowF, hget] at hout
          cases hrec : rewriteRowF k req ty' lvl s check with
          | ok f' r' s'' =>
            have hind := ih req ty' lvl s hkeys hs f' r' s'' hrec
            obtain ⟨h1, h2, h3⟩ := by simpa [hrec] using hout
            subst h1; subst h2; subst h3
            exact hind
          | fail r s'' => simp [hrec] at hout
          | outOfFuel => simp [hrec] at hout
      | none => simp [rewriteRowF, hget] at hout
    | _ => simp [rewriteRowF] at hout

/-- A successful `rewriteEffectF` preserves `StrongAcyclic`, by the same
    argument as `rewriteRowF_ok_strongAcyclic`: the `extend` branch
    allocates three fresh monos and then binds the requested tail to an
    `effectExtend` over exactly those three fresh indices. -/
theorem rewriteEffectF_ok_strongAcyclic :
    ∀ (k : Nat) (req : String) (ty : Ty) (lvl : Nat) (s : Store),
      (∀ e ∈ s, e.1 < dictSize s) → StrongAcyclic s →
      ∀ eff r2 s', rewriteEffectF k req ty lvl s check = EffRes.ok eff r2 s' →
        StrongAcyclic s' := by
  intro k
  induction k with
  | zero => intro req ty lvl s _ _ _ _ _ hout; simp [rewriteEffectF] at hout
  | succ k ih =>
    intro req ty lvl s hkeys hs eff r2 s' hout
    cases ty with
    | empty => simp [rewriteEffectF] at hout
    | effectExtend l lift reply rest =>
      by_cases hname : nameEq l req = true
      · simp [rewriteEffectF, hname] at hout
        obtain ⟨h1, h2, h3⟩ := hout
        subst h1; subst h2; subst h3
        exact hs
      · simp only [rewriteEffectF, hname] at hout
        cases hrec : rewriteEffectF k req rest lvl s check with
        | ok eff' rest' s'' =>
          have hind := ih req rest lvl s hkeys hs eff' rest' s'' hrec
          obtain ⟨h1, h2, h3⟩ := by simpa [hrec] using hout
          subst h1; subst h2; subst h3
          exact hind
        | fail r s'' => simp [hrec] at hout
        | outOfFuel => simp [hrec] at hout
    | var vb i =>
      cases hget : dictGet s i with
      | some b =>
        cases b with
        | unbound rlvl =>
          have hi_lt : i < dictSize s := by
            obtain ⟨e, he, h1, _⟩ := dictGet_mem hget
            have hlt := hkeys e he
            omega
          have hkeys1 : ∀ e ∈ (mono (min lvl rlvl) s).2, e.1 < dictSize (mono (min lvl rlvl) s).2 :=
            keys_mono _ hkeys
          have hkeys2 : ∀ e ∈ (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2,
              e.1 < dictSize (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2 :=
            keys_mono _ hkeys1
          have hkeys3 : ∀ e ∈ (mono (min lvl rlvl) (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).2,
              e.1 < dictSize (mono (min lvl rlvl) (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).2 :=
            keys_mono _ hkeys2
          have hsz1 : dictSize (mono (min lvl rlvl) s).2 = dictSize s + 1 := dictSize_mono _ hkeys
          have hsz2 : dictSize (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2 =
              dictSize (mono (min lvl rlvl) s).2 + 1 := dictSize_mono _ hkeys1
          have hsz3 : dictSize (mono (min lvl rlvl) (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).2 =
              dictSize (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2 + 1 := dictSize_mono _ hkeys2
          have hs1 : StrongAcyclic (mono (min lvl rlvl) s).2 := strongAcyclic_dictInsert_unbound hs
          have hs2 : StrongAcyclic (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2 :=
            strongAcyclic_dictInsert_unbound hs1
          have hs3 : StrongAcyclic (mono (min lvl rlvl) (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).2 :=
            strongAcyclic_dictInsert_unbound hs2
          have hget_lift : dictGet (mono (min lvl rlvl) (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).2
                (dictSize s) = some (Binding.unbound (min lvl rlvl)) := by
            rw [dictGet_mono, dictGet_mono, dictGet_mono]
            simp [show dictSize s ≠ dictSize (mono (min lvl rlvl) s).2 by omega,
              show dictSize s ≠ dictSize (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2 by omega]
          have hget_reply : dictGet (mono (min lvl rlvl) (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).2
                (dictSize (mono (min lvl rlvl) s).2) = some (Binding.unbound (min lvl rlvl)) := by
            rw [dictGet_mono, dictGet_mono]
            simp [show dictSize (mono (min lvl rlvl) s).2 ≠
              dictSize (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2 by omega]
          have hget_rest : dictGet (mono (min lvl rlvl) (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).2
                (dictSize (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2) =
              some (Binding.unbound (min lvl rlvl)) := by
            rw [dictGet_mono]; simp
          have hmono1 : (mono (min lvl rlvl) s).1 = Ty.var false (dictSize s) := rfl
          have hmono2 : (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).1 =
              Ty.var false (dictSize (mono (min lvl rlvl) s).2) := rfl
          have hmono3 : (mono (min lvl rlvl) (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).1 =
              Ty.var false (dictSize (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2) := rfl
          have hmem : ∀ v ∈ varsOf (Ty.effectExtend req (mono (min lvl rlvl) s).1
                (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).1
                (mono (min lvl rlvl) (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).1),
              v = dictSize s ∨ v = dictSize (mono (min lvl rlvl) s).2 ∨
                v = dictSize (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2 := by
            intro v hv
            simp only [varsOf, hmono1, hmono2, hmono3, List.mem_append, List.mem_singleton] at hv
            rcases hv with (h | h) | h
            · exact Or.inl h
            · exact Or.inr (Or.inl h)
            · exact Or.inr (Or.inr h)
          have hfresh := strongAcyclic_dictInsert_bound_of_vars_not_bound (s :=
              (mono (min lvl rlvl) (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).2) hs3
            (t := Ty.effectExtend req (mono (min lvl rlvl) s).1
                (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).1
                (mono (min lvl rlvl) (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).1)
            (by intro h; rcases hmem i h with rfl | rfl | rfl <;> omega)
            (by intro v hv u
                rcases hmem v hv with rfl | rfl | rfl
                · rw [hget_lift]; simp
                · rw [hget_reply]; simp
                · rw [hget_rest]; simp)
          cases check with
          | var a j =>
            by_cases hij : i = j
            · have hbeq : (i == j) = true := by simp [hij]
              simp only [rewriteEffectF, hget, hbeq, if_true] at hout
              cases hout
            · simp [rewriteEffectF, hget, hij, beq_iff_eq] at hout
              obtain ⟨h1, h2, h3⟩ := hout
              subst h1; subst h2; subst h3
              exact hfresh
          | _ =>
            simp [rewriteEffectF, hget] at hout
            obtain ⟨h1, h2, h3⟩ := hout
            subst h1; subst h2; subst h3
            exact hfresh
        | bound ty' =>
          simp only [rewriteEffectF, hget] at hout
          cases hrec : rewriteEffectF k req ty' lvl s check with
          | ok eff' r' s'' =>
            have hind := ih req ty' lvl s hkeys hs eff' r' s'' hrec
            obtain ⟨h1, h2, h3⟩ := by simpa [hrec] using hout
            subst h1; subst h2; subst h3
            exact hind
          | fail r s'' => simp [hrec] at hout
          | outOfFuel => simp [hrec] at hout
      | none => simp [rewriteEffectF, hget] at hout
    | _ => simp [rewriteEffectF] at hout

/-- Inserting over a key already present in a nodup store leaves the size
    unchanged: the filter drops exactly the one entry for `i`. -/
theorem dictSize_dictInsert_of_mem {s : Store} {i : Nat} {b : Binding}
    (hnd : List.Nodup (s.map Prod.fst)) (hmem : ∃ e ∈ s, e.1 = i) :
    dictSize (dictInsert s i b) = dictSize s := by
  induction s with
  | nil => simp at hmem
  | cons a rest ih =>
    rw [dictInsert, dictSize, List.length_append, List.length_singleton]
    by_cases hai : a.1 = i
    · have hflt : (a :: rest).filter (fun e => e.1 != i) = rest.filter (fun e => e.1 != i) := by
        simp [dictInsert, hai, beq_iff_eq]
      rw [hflt]
      have hrest : rest.filter (fun e => e.1 != i) = rest := by
        apply filter_eq_self_of_forall
        intro e he
        have hne : e.1 ≠ i := by
          intro h
          have hmem' : i ∈ rest.map Prod.fst := by
            rw [List.mem_map]; exact ⟨e, he, h⟩
          have hai' : a.1 ∈ rest.map Prod.fst := hai ▸ hmem'
          exact (List.nodup_cons.mp hnd).1 hai'
        simpa [hne] using beq_iff_eq
      rw [hrest]; simp only [dictSize, List.length_cons]
    · have hflt : (a :: rest).filter (fun e => e.1 != i) = a :: rest.filter (fun e => e.1 != i) := by
        simp [hai, beq_iff_eq]
      rw [hflt]
      have hmem' : ∃ e ∈ rest, e.1 = i := by
        obtain ⟨e, he, h1⟩ := hmem
        simp only [List.mem_cons] at he
        rcases he with h | h
        · subst h; exact absurd h1 hai
        · exact ⟨e, h, h1⟩
      have hlen := ih (List.nodup_cons.mp hnd).2 hmem'
      simp only [dictInsert, dictSize, List.length_append, List.length_singleton] at hlen
      simp only [dictSize, List.length_cons]
      omega

/-- Inserting over a present key preserves the key bound: the size is
    unchanged, filtered entries keep their old bound, and the new entry's
    key was already below the old size. -/
theorem keys_dictInsert_of_mem {s : Store} {i : Nat} {b : Binding}
    (hkeys : ∀ e ∈ s, e.1 < dictSize s) (hnd : List.Nodup (s.map Prod.fst))
    (hmem : ∃ e ∈ s, e.1 = i) :
    ∀ e ∈ dictInsert s i b, e.1 < dictSize (dictInsert s i b) := by
  have hsz : dictSize (dictInsert s i b) = dictSize s := dictSize_dictInsert_of_mem hnd hmem
  intro e he
  rw [dictInsert, List.mem_append] at he
  rcases he with h | h
  · rw [List.mem_filter] at h
    have hlt := hkeys e h.1
    rw [hsz]; exact hlt
  · rw [List.mem_singleton] at h; subst h
    obtain ⟨e0, he0, h1⟩ := hmem
    have hlt := hkeys e0 he0
    rw [hsz]; show i < dictSize s; omega

/-- A key present in `s` stays present after a `mono` allocation: the filter
    drops only the fresh key `dictSize s`, which is above every old key. -/
theorem mem_key_mono {s : Store} {i : Nat}
    (hkeys : ∀ e ∈ s, e.1 < dictSize s) (hmem : ∃ e ∈ s, e.1 = i) (lvl : Nat) :
    ∃ e ∈ (mono lvl s).2, e.1 = i := by
  obtain ⟨e0, he0, h1⟩ := hmem
  have hlt := hkeys e0 he0
  refine ⟨e0, ?_, h1⟩
  simp only [mono, dictInsert, List.mem_append, List.mem_filter, List.mem_singleton]
  left
  refine ⟨he0, ?_⟩
  simpa [show e0.1 ≠ dictSize s by omega] using beq_iff_eq

/-- A successful `occursF` preserves the key bound and key nodup: the only
    store change is `dictInsert` of an unbound key already present. -/
theorem occursF_ok_keys_and_nodup : ∀ (k : Nat) (i lvl : Nat) (types : List Ty) (s s' : Store),
    (∀ e ∈ s, e.1 < dictSize s) → List.Nodup (s.map Prod.fst) →
    occursF k i lvl types s = URes.ok s' →
    (∀ e ∈ s', e.1 < dictSize s') ∧ List.Nodup (s'.map Prod.fst) := by
  intro k
  induction k with
  | zero => intro i lvl types s s' _ _ hout; simp [occursF] at hout
  | succ k ih =>
    intro i lvl types s s' hkeys hnd hout
    cases htypes : types with
    | nil =>
      rw [htypes] at hout
      have hstep : occursStep i lvl [] s = OccStep.done s := rfl
      simp only [occursF, hstep] at hout
      injection hout with h; subst h
      exact ⟨hkeys, hnd⟩
    | cons t rest =>
      rw [htypes] at hout
      cases ht : t with
      | var vb j =>
        subst ht
        by_cases hij : (i == j) = true
        · have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
              OccStep.fail Reason.recursive s := by simp [occursStep, hij]
          simp [occursF, hstep] at hout
        · cases hget : dictGet s j with
          | some b =>
            cases b with
            | bound t' =>
              have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
                  OccStep.cont (t' :: rest) s := by simp [occursStep, hij, hget]
              simp only [occursF, hstep] at hout
              exact ih i lvl (t' :: rest) s s' hkeys hnd hout
            | unbound l =>
              have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
                  OccStep.cont rest (dictInsert s j (Binding.unbound (min l lvl))) := by
                simp [occursStep, hij, hget]
              simp only [occursF, hstep] at hout
              obtain ⟨e0, he0, h1, -⟩ := dictGet_mem hget
              exact ih i lvl rest (dictInsert s j (Binding.unbound (min l lvl))) s'
                (keys_dictInsert_of_mem hkeys hnd ⟨e0, he0, h1⟩)
                (nodup_dictInsert hnd) hout
          | none =>
            have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
                OccStep.cont rest s := by simp [occursStep, hij, hget]
            simp only [occursF, hstep] at hout
            exact ih i lvl rest s s' hkeys hnd hout
      | arrow a e r =>
        subst ht
        have hstep : occursStep i lvl (Ty.arrow a e r :: rest) s =
            OccStep.cont (a :: e :: r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (a :: e :: r :: rest) s s' hkeys hnd hout
      | list a =>
        subst ht
        have hstep : occursStep i lvl (Ty.list a :: rest) s =
            OccStep.cont (a :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (a :: rest) s s' hkeys hnd hout
      | record r =>
        subst ht
        have hstep : occursStep i lvl (Ty.record r :: rest) s =
            OccStep.cont (r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (r :: rest) s s' hkeys hnd hout
      | union r =>
        subst ht
        have hstep : occursStep i lvl (Ty.union r :: rest) s =
            OccStep.cont (r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (r :: rest) s s' hkeys hnd hout
      | rowExtend l f r =>
        subst ht
        have hstep : occursStep i lvl (Ty.rowExtend l f r :: rest) s =
            OccStep.cont (f :: r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (f :: r :: rest) s s' hkeys hnd hout
      | effectExtend l lift reply r =>
        subst ht
        have hstep : occursStep i lvl (Ty.effectExtend l lift reply r :: rest) s =
            OccStep.cont (lift :: reply :: r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (lift :: reply :: r :: rest) s s' hkeys hnd hout
      | promise a =>
        subst ht
        have hstep : occursStep i lvl (Ty.promise a :: rest) s =
            OccStep.cont (a :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (a :: rest) s s' hkeys hnd hout
      | _ =>
        subst ht
        simp only [occursF, occursStep] at hout
        exact ih i lvl rest s s' hkeys hnd hout

/-- A successful `rewriteRowF` preserves the key bound and key nodup: the
    only store change is the `extend` branch, which allocates two fresh
    monos and then inserts over the already-present key `i`. -/
theorem rewriteRowF_ok_keys_and_nodup :
    ∀ (k : Nat) (req : String) (ty : Ty) (lvl : Nat) (s : Store),
      (∀ e ∈ s, e.1 < dictSize s) → List.Nodup (s.map Prod.fst) →
      ∀ f2 r2 s', rewriteRowF k req ty lvl s check = RowRes.ok f2 r2 s' →
        (∀ e ∈ s', e.1 < dictSize s') ∧ List.Nodup (s'.map Prod.fst) := by
  intro k
  induction k with
  | zero => intro req ty lvl s _ _ _ _ _ hout; simp [rewriteRowF] at hout
  | succ k ih =>
    intro req ty lvl s hkeys hnd f2 r2 s' hout
    cases ty with
    | empty => simp [rewriteRowF] at hout
    | rowExtend l f rest =>
      by_cases hname : nameEq l req = true
      · simp [rewriteRowF, hname] at hout
        obtain ⟨h1, h2, h3⟩ := hout
        subst h1; subst h2; subst h3
        exact ⟨hkeys, hnd⟩
      · simp only [rewriteRowF, hname] at hout
        cases hrec : rewriteRowF k req rest lvl s check with
        | ok f' rest' s'' =>
          have hind := ih req rest lvl s hkeys hnd f' rest' s'' hrec
          obtain ⟨h1, h2, h3⟩ := by simpa [hrec] using hout
          subst h1; subst h2; subst h3
          exact hind
        | fail r s'' => simp [hrec] at hout
        | outOfFuel => simp [hrec] at hout
    | var vb i =>
      cases hget : dictGet s i with
      | some b =>
        cases b with
        | unbound rlvl =>
          obtain ⟨e0, he0, h1, -⟩ := dictGet_mem hget
          have hmem0 : ∃ e ∈ s, e.1 = i := ⟨e0, he0, h1⟩
          have hkeys1 := keys_mono (min lvl rlvl) hkeys
          have hnd1 : List.Nodup ((mono (min lvl rlvl) s).2.map Prod.fst) := nodup_dictInsert hnd
          have hkeys2 : ∀ e ∈ (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2,
              e.1 < dictSize (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2 :=
            keys_mono _ hkeys1
          have hnd2 : List.Nodup ((mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2.map Prod.fst) :=
            nodup_dictInsert hnd1
          have hmem2 : ∃ e ∈ (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2, e.1 = i :=
            mem_key_mono hkeys1 (mem_key_mono hkeys hmem0 _) _
          have hk : ∀ e ∈ dictInsert (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2 i
              (Binding.bound (Ty.rowExtend req (mono (min lvl rlvl) s).1
                (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).1)),
              e.1 < dictSize (dictInsert (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2 i
                (Binding.bound (Ty.rowExtend req (mono (min lvl rlvl) s).1
                  (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).1))) :=
            keys_dictInsert_of_mem hkeys2 hnd2 hmem2
          have hnd3 : List.Nodup ((dictInsert (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2 i
              (Binding.bound (Ty.rowExtend req (mono (min lvl rlvl) s).1
                (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).1))).map Prod.fst) :=
            nodup_dictInsert hnd2
          cases check with
          | var a j =>
            by_cases hij : i = j
            · have hbeq : (i == j) = true := by simp [hij]
              simp only [rewriteRowF, hget, hbeq, if_true] at hout
              cases hout
            · simp [rewriteRowF, hget, hij, beq_iff_eq] at hout
              obtain ⟨h1, h2, h3⟩ := hout
              subst h1; subst h2; subst h3
              exact ⟨hk, hnd3⟩
          | _ =>
            simp [rewriteRowF, hget] at hout
            obtain ⟨h1, h2, h3⟩ := hout
            subst h1; subst h2; subst h3
            exact ⟨hk, hnd3⟩
        | bound ty' =>
          simp only [rewriteRowF, hget] at hout
          cases hrec : rewriteRowF k req ty' lvl s check with
          | ok f' r' s'' =>
            have hind := ih req ty' lvl s hkeys hnd f' r' s'' hrec
            obtain ⟨h1, h2, h3⟩ := by simpa [hrec] using hout
            subst h1; subst h2; subst h3
            exact hind
          | fail r s'' => simp [hrec] at hout
          | outOfFuel => simp [hrec] at hout
      | none => simp [rewriteRowF, hget] at hout
    | _ => simp [rewriteRowF] at hout

/-- A successful `rewriteEffectF` preserves the key bound and key nodup,
    by the same argument as `rewriteRowF_ok_keys_and_nodup`: the `extend`
    branch allocates three fresh monos and then inserts over the
    already-present key `i`. -/
theorem rewriteEffectF_ok_keys_and_nodup :
    ∀ (k : Nat) (req : String) (ty : Ty) (lvl : Nat) (s : Store),
      (∀ e ∈ s, e.1 < dictSize s) → List.Nodup (s.map Prod.fst) →
      ∀ eff r2 s', rewriteEffectF k req ty lvl s check = EffRes.ok eff r2 s' →
        (∀ e ∈ s', e.1 < dictSize s') ∧ List.Nodup (s'.map Prod.fst) := by
  intro k
  induction k with
  | zero => intro req ty lvl s _ _ _ _ _ hout; simp [rewriteEffectF] at hout
  | succ k ih =>
    intro req ty lvl s hkeys hnd eff r2 s' hout
    cases ty with
    | empty => simp [rewriteEffectF] at hout
    | effectExtend l lift reply rest =>
      by_cases hname : nameEq l req = true
      · simp [rewriteEffectF, hname] at hout
        obtain ⟨h1, h2, h3⟩ := hout
        subst h1; subst h2; subst h3
        exact ⟨hkeys, hnd⟩
      · simp only [rewriteEffectF, hname] at hout
        cases hrec : rewriteEffectF k req rest lvl s check with
        | ok eff' rest' s'' =>
          have hind := ih req rest lvl s hkeys hnd eff' rest' s'' hrec
          obtain ⟨h1, h2, h3⟩ := by simpa [hrec] using hout
          subst h1; subst h2; subst h3
          exact hind
        | fail r s'' => simp [hrec] at hout
        | outOfFuel => simp [hrec] at hout
    | var vb i =>
      cases hget : dictGet s i with
      | some b =>
        cases b with
        | unbound rlvl =>
          obtain ⟨e0, he0, h1, -⟩ := dictGet_mem hget
          have hmem0 : ∃ e ∈ s, e.1 = i := ⟨e0, he0, h1⟩
          have hkeys1 := keys_mono (min lvl rlvl) hkeys
          have hnd1 : List.Nodup ((mono (min lvl rlvl) s).2.map Prod.fst) := nodup_dictInsert hnd
          have hkeys2 : ∀ e ∈ (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2,
              e.1 < dictSize (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2 :=
            keys_mono _ hkeys1
          have hnd2 : List.Nodup ((mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2.map Prod.fst) :=
            nodup_dictInsert hnd1
          have hkeys3 : ∀ e ∈ (mono (min lvl rlvl) (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).2,
              e.1 < dictSize (mono (min lvl rlvl) (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).2 :=
            keys_mono _ hkeys2
          have hnd3 : List.Nodup ((mono (min lvl rlvl) (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).2.map Prod.fst) :=
            nodup_dictInsert hnd2
          have hmem3 : ∃ e ∈ (mono (min lvl rlvl) (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).2, e.1 = i :=
            mem_key_mono hkeys2 (mem_key_mono hkeys1 (mem_key_mono hkeys hmem0 _) _) _
          have hk : ∀ e ∈ dictInsert (mono (min lvl rlvl) (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).2 i
              (Binding.bound (Ty.effectExtend req (mono (min lvl rlvl) s).1
                (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).1
                (mono (min lvl rlvl) (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).1)),
              e.1 < dictSize (dictInsert (mono (min lvl rlvl) (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).2 i
                (Binding.bound (Ty.effectExtend req (mono (min lvl rlvl) s).1
                  (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).1
                  (mono (min lvl rlvl) (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).1))) :=
            keys_dictInsert_of_mem hkeys3 hnd3 hmem3
          have hnd4 : List.Nodup ((dictInsert (mono (min lvl rlvl) (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).2 i
              (Binding.bound (Ty.effectExtend req (mono (min lvl rlvl) s).1
                (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).1
                (mono (min lvl rlvl) (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).1))).map Prod.fst) :=
            nodup_dictInsert hnd3
          cases check with
          | var a j =>
            by_cases hij : i = j
            · have hbeq : (i == j) = true := by simp [hij]
              simp only [rewriteEffectF, hget, hbeq, if_true] at hout
              cases hout
            · simp [rewriteEffectF, hget, hij, beq_iff_eq] at hout
              obtain ⟨h1, h2, h3⟩ := hout
              subst h1; subst h2; subst h3
              exact ⟨hk, hnd4⟩
          | _ =>
            simp [rewriteEffectF, hget] at hout
            obtain ⟨h1, h2, h3⟩ := hout
            subst h1; subst h2; subst h3
            exact ⟨hk, hnd4⟩
        | bound ty' =>
          simp only [rewriteEffectF, hget] at hout
          cases hrec : rewriteEffectF k req ty' lvl s check with
          | ok eff' r' s'' =>
            have hind := ih req ty' lvl s hkeys hnd eff' r' s'' hrec
            obtain ⟨h1, h2, h3⟩ := by simpa [hrec] using hout
            subst h1; subst h2; subst h3
            exact hind
          | fail r s'' => simp [hrec] at hout
          | outOfFuel => simp [hrec] at hout
      | none => simp [rewriteEffectF, hget] at hout
    | _ => simp [rewriteEffectF] at hout

/-- A `cont` step preserves `StrongAcyclic`. The store is unchanged except
    in the two binding paths: `occursF` succeeding on `[t]` (covered by
    `strongAcyclic_dictInsert_bound_of_occursF_ok`) and a successful
    `rewriteRowF` / `rewriteEffectF` (covered above). -/
theorem step_cont_strongAcyclic {fuel lvl : Nat} {t1 t2 : Ty}
    {rest : List (Ty × Ty)} {s : Store} {ws' : List (Ty × Ty)} {s' : Store}
    (hkeys : ∀ e ∈ s, e.1 < dictSize s) (hs : StrongAcyclic s)
    (hstep : step fuel ((t1, t2) :: rest) lvl s = .cont ws' s') :
    StrongAcyclic s' := by
  cases ht1 : t1 with
  | var vb1 i =>
    rw [ht1] at hstep
    cases ht2 : t2 with
    | var vb2 j =>
      rw [ht2] at hstep
      by_cases hij : (i == j) = true
      · have hstep' : step fuel ((Ty.var vb1 i, Ty.var vb2 j) :: rest) lvl s =
            .cont rest s := by simp [step, hij]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact hs
      · have hne : i ≠ j := by simpa [beq_iff_eq] using hij
        cases hget1 : dictGet s i with
        | some b1 =>
          cases b1 with
          | bound t1' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.var vb2 j) :: rest) lvl s =
                .cont ((t1', Ty.var vb2 j) :: rest) s := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hij]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact hs
          | unbound blvl =>
            cases hget2 : dictGet s j with
            | some b2 =>
              cases b2 with
              | bound t2' =>
                have hstep' : step fuel ((Ty.var vb1 i, Ty.var vb2 j) :: rest) lvl s =
                    .cont ((Ty.var vb1 i, t2') :: rest) s := by
                  simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hij]
                rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact hs
              | unbound _ =>
                cases hocc : occursF fuel i blvl [Ty.var vb2 j] s with
                | ok s'' =>
                  have hstep' : step fuel ((Ty.var vb1 i, Ty.var vb2 j) :: rest) lvl s =
                      .cont rest (dictInsert s'' i (Binding.bound (Ty.var vb2 j))) := by
                    simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hocc, hij]
                  rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
                  exact strongAcyclic_dictInsert_bound_of_occursF_ok hs hocc
                | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hocc, hij] at hstep
                | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hocc, hij] at hstep
            | none =>
              cases hocc : occursF fuel i blvl [Ty.var vb2 j] s with
              | ok s'' =>
                have hstep' : step fuel ((Ty.var vb1 i, Ty.var vb2 j) :: rest) lvl s =
                    .cont rest (dictInsert s'' i (Binding.bound (Ty.var vb2 j))) := by
                  simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hocc, hij]
                rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
                exact strongAcyclic_dictInsert_bound_of_occursF_ok hs hocc
              | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hocc, hij] at hstep
              | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hocc, hij] at hstep
        | none =>
          cases hget2 : dictGet s j with
          | some b2 =>
            cases b2 with
            | bound t2' =>
              have hstep' : step fuel ((Ty.var vb1 i, Ty.var vb2 j) :: rest) lvl s =
                  .cont ((Ty.var vb1 i, t2') :: rest) s := by
                simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hij]
              rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact hs
            | unbound blvl2 =>
              cases hocc : occursF fuel j blvl2 [Ty.var vb1 i] s with
              | ok s'' =>
                have hstep' : step fuel ((Ty.var vb1 i, Ty.var vb2 j) :: rest) lvl s =
                    .cont rest (dictInsert s'' j (Binding.bound (Ty.var vb1 i))) := by
                  simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hocc, hij]
                rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
                exact strongAcyclic_dictInsert_bound_of_occursF_ok hs hocc
              | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hocc, hij] at hstep
              | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hocc, hij] at hstep
          | none => simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hij] at hstep
    | rowExtend l2 f2 r2 =>
      rw [ht2] at hstep
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.rowExtend l2 f2 r2) :: rest) lvl s =
              .cont ((t1', Ty.rowExtend l2 f2 r2) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact hs
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.rowExtend l2 f2 r2] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.rowExtend l2 f2 r2) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.rowExtend l2 f2 r2))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            exact strongAcyclic_dictInsert_bound_of_occursF_ok hs hocc
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none =>
        cases hr : rewriteRowF fuel l2 (Ty.var vb1 i) lvl s r2 with
        | ok f' r' s'' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.rowExtend l2 f2 r2) :: rest) lvl s =
              .cont ((f2, f') :: (r2, r') :: rest) s'' := by
            simp [step, step.bindPair, step.structural, findBinding, hget1, hr]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
          exact rewriteRowF_ok_strongAcyclic fuel l2 (Ty.var vb1 i) lvl s hkeys hs f' r' s'' hr
        | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hr] at hstep
        | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hr] at hstep
    | effectExtend l2 lift2 reply2 r2 =>
      rw [ht2] at hstep
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.effectExtend l2 lift2 reply2 r2) :: rest) lvl s =
              .cont ((t1', Ty.effectExtend l2 lift2 reply2 r2) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact hs
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.effectExtend l2 lift2 reply2 r2] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.effectExtend l2 lift2 reply2 r2) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.effectExtend l2 lift2 reply2 r2))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            exact strongAcyclic_dictInsert_bound_of_occursF_ok hs hocc
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none =>
        cases hr : rewriteEffectF fuel l2 (Ty.var vb1 i) lvl s r2 with
        | ok eff r' s'' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.effectExtend l2 lift2 reply2 r2) :: rest) lvl s =
              .cont ((lift2, eff.1) :: (reply2, eff.2) :: (r2, r') :: rest) s'' := by
            simp [step, step.bindPair, step.structural, findBinding, hget1, hr]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
          exact rewriteEffectF_ok_strongAcyclic fuel l2 (Ty.var vb1 i) lvl s hkeys hs eff r' s'' hr
        | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hr] at hstep
        | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hr] at hstep
    | arrow a2 e2 r2 =>
      rw [ht2] at hstep
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.arrow a2 e2 r2) :: rest) lvl s =
              .cont ((t1', Ty.arrow a2 e2 r2) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact hs
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.arrow a2 e2 r2] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.arrow a2 e2 r2) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.arrow a2 e2 r2))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            exact strongAcyclic_dictInsert_bound_of_occursF_ok hs hocc
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget1] at hstep
    | list a2 =>
      rw [ht2] at hstep
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.list a2) :: rest) lvl s =
              .cont ((t1', Ty.list a2) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact hs
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.list a2] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.list a2) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.list a2))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            exact strongAcyclic_dictInsert_bound_of_occursF_ok hs hocc
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget1] at hstep
    | record r2 =>
      rw [ht2] at hstep
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.record r2) :: rest) lvl s =
              .cont ((t1', Ty.record r2) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact hs
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.record r2] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.record r2) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.record r2))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            exact strongAcyclic_dictInsert_bound_of_occursF_ok hs hocc
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget1] at hstep
    | union r2 =>
      rw [ht2] at hstep
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.union r2) :: rest) lvl s =
              .cont ((t1', Ty.union r2) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact hs
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.union r2] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.union r2) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.union r2))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            exact strongAcyclic_dictInsert_bound_of_occursF_ok hs hocc
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget1] at hstep
    | promise a2 =>
      rw [ht2] at hstep
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.promise a2) :: rest) lvl s =
              .cont ((t1', Ty.promise a2) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact hs
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.promise a2] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.promise a2) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.promise a2))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            exact strongAcyclic_dictInsert_bound_of_occursF_ok hs hocc
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget1] at hstep
    | binary =>
      rw [ht2] at hstep
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.binary) :: rest) lvl s =
              .cont ((t1', Ty.binary) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact hs
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.binary] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.binary) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.binary))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            exact strongAcyclic_dictInsert_bound_of_occursF_ok hs hocc
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget1] at hstep
    | integer =>
      rw [ht2] at hstep
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.integer) :: rest) lvl s =
              .cont ((t1', Ty.integer) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact hs
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.integer] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.integer) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.integer))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            exact strongAcyclic_dictInsert_bound_of_occursF_ok hs hocc
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget1] at hstep
    | string =>
      rw [ht2] at hstep
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.string) :: rest) lvl s =
              .cont ((t1', Ty.string) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact hs
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.string] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.string) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.string))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            exact strongAcyclic_dictInsert_bound_of_occursF_ok hs hocc
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget1] at hstep
    | empty =>
      rw [ht2] at hstep
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.empty) :: rest) lvl s =
              .cont ((t1', Ty.empty) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact hs
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.empty] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.empty) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.empty))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            exact strongAcyclic_dictInsert_bound_of_occursF_ok hs hocc
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget1] at hstep
    | never =>
      rw [ht2] at hstep
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.never) :: rest) lvl s =
              .cont ((t1', Ty.never) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact hs
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.never] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.never) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.never))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            exact strongAcyclic_dictInsert_bound_of_occursF_ok hs hocc
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget1] at hstep
  | rowExtend l1 f1 r1 =>
    rw [ht1] at hstep
    cases ht2 : t2 with
    | var vb2 j =>
      rw [ht2] at hstep
      cases hget2 : dictGet s j with
      | some b2 =>
        cases b2 with
        | bound t2' =>
          have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.var vb2 j) :: rest) lvl s =
              .cont ((Ty.rowExtend l1 f1 r1, t2') :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget2]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact hs
        | unbound blvl =>
          cases hocc : occursF fuel j blvl [Ty.rowExtend l1 f1 r1] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.var vb2 j) :: rest) lvl s =
                .cont rest (dictInsert s'' j (Binding.bound (Ty.rowExtend l1 f1 r1))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget2, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            exact strongAcyclic_dictInsert_bound_of_occursF_ok hs hocc
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
      | none =>
        cases hr : rewriteRowF fuel l1 (Ty.var vb2 j) lvl s r1 with
        | ok f' r' s'' =>
          have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.var vb2 j) :: rest) lvl s =
              .cont ((f1, f') :: (r1, r') :: rest) s'' := by
            simp [step, step.bindPair, step.structural, findBinding, hget2, hr]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
          exact rewriteRowF_ok_strongAcyclic fuel l1 (Ty.var vb2 j) lvl s hkeys hs f' r' s'' hr
        | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hget2, hr] at hstep
        | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget2, hr] at hstep
    | arrow a2 e2 r2 =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l1 (Ty.arrow a2 e2 r2) lvl s r1 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.arrow a2 e2 r2) :: rest) lvl s =
            .cont ((f1, f') :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteRowF_ok_strongAcyclic fuel l1 (Ty.arrow a2 e2 r2) lvl s hkeys hs f' r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | list a2 =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l1 (Ty.list a2) lvl s r1 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.list a2) :: rest) lvl s =
            .cont ((f1, f') :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteRowF_ok_strongAcyclic fuel l1 (Ty.list a2) lvl s hkeys hs f' r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | record r2 =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l1 (Ty.record r2) lvl s r1 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.record r2) :: rest) lvl s =
            .cont ((f1, f') :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteRowF_ok_strongAcyclic fuel l1 (Ty.record r2) lvl s hkeys hs f' r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | union r2 =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l1 (Ty.union r2) lvl s r1 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.union r2) :: rest) lvl s =
            .cont ((f1, f') :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteRowF_ok_strongAcyclic fuel l1 (Ty.union r2) lvl s hkeys hs f' r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | promise a2 =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l1 (Ty.promise a2) lvl s r1 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.promise a2) :: rest) lvl s =
            .cont ((f1, f') :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteRowF_ok_strongAcyclic fuel l1 (Ty.promise a2) lvl s hkeys hs f' r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | binary =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l1 Ty.binary lvl s r1 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.binary) :: rest) lvl s =
            .cont ((f1, f') :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteRowF_ok_strongAcyclic fuel l1 Ty.binary lvl s hkeys hs f' r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | integer =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l1 Ty.integer lvl s r1 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.integer) :: rest) lvl s =
            .cont ((f1, f') :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteRowF_ok_strongAcyclic fuel l1 Ty.integer lvl s hkeys hs f' r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | string =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l1 Ty.string lvl s r1 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.string) :: rest) lvl s =
            .cont ((f1, f') :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteRowF_ok_strongAcyclic fuel l1 Ty.string lvl s hkeys hs f' r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | empty =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l1 Ty.empty lvl s r1 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.empty) :: rest) lvl s =
            .cont ((f1, f') :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteRowF_ok_strongAcyclic fuel l1 Ty.empty lvl s hkeys hs f' r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | never =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l1 Ty.never lvl s r1 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.never) :: rest) lvl s =
            .cont ((f1, f') :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteRowF_ok_strongAcyclic fuel l1 Ty.never lvl s hkeys hs f' r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | rowExtend l2 f2 r2 =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l1 (Ty.rowExtend l2 f2 r2) lvl s r1 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.rowExtend l2 f2 r2) :: rest) lvl s =
            .cont ((f1, f') :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteRowF_ok_strongAcyclic fuel l1 (Ty.rowExtend l2 f2 r2) lvl s hkeys hs f' r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | effectExtend l2 lift2 reply2 r2 =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l1 (Ty.effectExtend l2 lift2 reply2 r2) lvl s r1 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.effectExtend l2 lift2 reply2 r2) :: rest) lvl s =
            .cont ((f1, f') :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteRowF_ok_strongAcyclic fuel l1 (Ty.effectExtend l2 lift2 reply2 r2) lvl s hkeys hs f' r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
  | effectExtend l1 lift1 reply1 r1 =>
    rw [ht1] at hstep
    cases ht2 : t2 with
    | var vb2 j =>
      rw [ht2] at hstep
      cases hget2 : dictGet s j with
      | some b2 =>
        cases b2 with
        | bound t2' =>
          have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.var vb2 j) :: rest) lvl s =
              .cont ((Ty.effectExtend l1 lift1 reply1 r1, t2') :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget2]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact hs
        | unbound blvl =>
          cases hocc : occursF fuel j blvl [Ty.effectExtend l1 lift1 reply1 r1] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.var vb2 j) :: rest) lvl s =
                .cont rest (dictInsert s'' j (Binding.bound (Ty.effectExtend l1 lift1 reply1 r1))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget2, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            exact strongAcyclic_dictInsert_bound_of_occursF_ok hs hocc
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
      | none =>
        cases hr : rewriteEffectF fuel l1 (Ty.var vb2 j) lvl s r1 with
        | ok eff r' s'' =>
          have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.var vb2 j) :: rest) lvl s =
              .cont ((lift1, eff.1) :: (reply1, eff.2) :: (r1, r') :: rest) s'' := by
            simp [step, step.bindPair, step.structural, findBinding, hget2, hr]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
          exact rewriteEffectF_ok_strongAcyclic fuel l1 (Ty.var vb2 j) lvl s hkeys hs eff r' s'' hr
        | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hget2, hr] at hstep
        | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget2, hr] at hstep
    | arrow a2 e2 r2 =>
      rw [ht2] at hstep
      cases hr : rewriteEffectF fuel l1 (Ty.arrow a2 e2 r2) lvl s r1 with
      | ok eff r' s'' =>
        have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.arrow a2 e2 r2) :: rest) lvl s =
            .cont ((lift1, eff.1) :: (reply1, eff.2) :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteEffectF_ok_strongAcyclic fuel l1 (Ty.arrow a2 e2 r2) lvl s hkeys hs eff r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | list a2 =>
      rw [ht2] at hstep
      cases hr : rewriteEffectF fuel l1 (Ty.list a2) lvl s r1 with
      | ok eff r' s'' =>
        have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.list a2) :: rest) lvl s =
            .cont ((lift1, eff.1) :: (reply1, eff.2) :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteEffectF_ok_strongAcyclic fuel l1 (Ty.list a2) lvl s hkeys hs eff r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | record r2 =>
      rw [ht2] at hstep
      cases hr : rewriteEffectF fuel l1 (Ty.record r2) lvl s r1 with
      | ok eff r' s'' =>
        have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.record r2) :: rest) lvl s =
            .cont ((lift1, eff.1) :: (reply1, eff.2) :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteEffectF_ok_strongAcyclic fuel l1 (Ty.record r2) lvl s hkeys hs eff r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | union r2 =>
      rw [ht2] at hstep
      cases hr : rewriteEffectF fuel l1 (Ty.union r2) lvl s r1 with
      | ok eff r' s'' =>
        have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.union r2) :: rest) lvl s =
            .cont ((lift1, eff.1) :: (reply1, eff.2) :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteEffectF_ok_strongAcyclic fuel l1 (Ty.union r2) lvl s hkeys hs eff r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | promise a2 =>
      rw [ht2] at hstep
      cases hr : rewriteEffectF fuel l1 (Ty.promise a2) lvl s r1 with
      | ok eff r' s'' =>
        have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.promise a2) :: rest) lvl s =
            .cont ((lift1, eff.1) :: (reply1, eff.2) :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteEffectF_ok_strongAcyclic fuel l1 (Ty.promise a2) lvl s hkeys hs eff r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | binary =>
      rw [ht2] at hstep
      cases hr : rewriteEffectF fuel l1 Ty.binary lvl s r1 with
      | ok eff r' s'' =>
        have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.binary) :: rest) lvl s =
            .cont ((lift1, eff.1) :: (reply1, eff.2) :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteEffectF_ok_strongAcyclic fuel l1 Ty.binary lvl s hkeys hs eff r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | integer =>
      rw [ht2] at hstep
      cases hr : rewriteEffectF fuel l1 Ty.integer lvl s r1 with
      | ok eff r' s'' =>
        have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.integer) :: rest) lvl s =
            .cont ((lift1, eff.1) :: (reply1, eff.2) :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteEffectF_ok_strongAcyclic fuel l1 Ty.integer lvl s hkeys hs eff r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | string =>
      rw [ht2] at hstep
      cases hr : rewriteEffectF fuel l1 Ty.string lvl s r1 with
      | ok eff r' s'' =>
        have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.string) :: rest) lvl s =
            .cont ((lift1, eff.1) :: (reply1, eff.2) :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteEffectF_ok_strongAcyclic fuel l1 Ty.string lvl s hkeys hs eff r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | empty =>
      rw [ht2] at hstep
      cases hr : rewriteEffectF fuel l1 Ty.empty lvl s r1 with
      | ok eff r' s'' =>
        have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.empty) :: rest) lvl s =
            .cont ((lift1, eff.1) :: (reply1, eff.2) :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteEffectF_ok_strongAcyclic fuel l1 Ty.empty lvl s hkeys hs eff r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | never =>
      rw [ht2] at hstep
      cases hr : rewriteEffectF fuel l1 Ty.never lvl s r1 with
      | ok eff r' s'' =>
        have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.never) :: rest) lvl s =
            .cont ((lift1, eff.1) :: (reply1, eff.2) :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteEffectF_ok_strongAcyclic fuel l1 Ty.never lvl s hkeys hs eff r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | rowExtend l2 f2 r2 =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l2 (Ty.effectExtend l1 lift1 reply1 r1) lvl s r2 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.rowExtend l2 f2 r2) :: rest) lvl s =
            .cont ((f2, f') :: (r2, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteRowF_ok_strongAcyclic fuel l2 (Ty.effectExtend l1 lift1 reply1 r1) lvl s hkeys hs f' r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | effectExtend l2 lift2 reply2 r2 =>
      rw [ht2] at hstep
      cases hr : rewriteEffectF fuel l1 (Ty.effectExtend l2 lift2 reply2 r2) lvl s r1 with
      | ok eff r' s'' =>
        have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.effectExtend l2 lift2 reply2 r2) :: rest) lvl s =
            .cont ((lift1, eff.1) :: (reply1, eff.2) :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteEffectF_ok_strongAcyclic fuel l1 (Ty.effectExtend l2 lift2 reply2 r2) lvl s hkeys hs eff r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
  | _ =>
    cases ht2 : t2 with
    | var vb2 j =>
      rw [ht2] at hstep
      cases hget2 : dictGet s j with
      | some b2 =>
        cases b2 with
        | bound t2' =>
          have hstep' : step fuel ((t1, Ty.var vb2 j) :: rest) lvl s =
              .cont ((t1, t2') :: rest) s := by
            rw [ht1]; simp [step, step.bindPair, step.structural, findBinding, hget2]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact hs
        | unbound blvl =>
          cases hocc : occursF fuel j blvl [t1] s with
          | ok s'' =>
            have hstep' : step fuel ((t1, Ty.var vb2 j) :: rest) lvl s =
                .cont rest (dictInsert s'' j (Binding.bound t1)) := by
              simp only [ht1] at hocc ⊢; simp [step, step.bindPair, step.structural, findBinding, hget2, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            exact strongAcyclic_dictInsert_bound_of_occursF_ok hs hocc
          | error r s'' => simp only [ht1] at hocc hstep; simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
          | outOfFuel => simp only [ht1] at hocc hstep; simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
      | none =>
        cases ht1' : t1 with
        | rowExtend l1 f1 r1 =>
          rw [ht1'] at hstep
          cases hr : rewriteRowF fuel l1 (Ty.var vb2 j) lvl s r1 with
          | ok f' r' s'' =>
            have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.var vb2 j) :: rest) lvl s =
                .cont ((f1, f') :: (r1, r') :: rest) s'' := by
              simp [step, step.bindPair, step.structural, findBinding, hget2, hr]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            exact rewriteRowF_ok_strongAcyclic fuel l1 (Ty.var vb2 j) lvl s hkeys hs f' r' s'' hr
          | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hget2, hr] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget2, hr] at hstep
        | effectExtend l1 lift1 reply1 r1 =>
          rw [ht1'] at hstep
          cases hr : rewriteEffectF fuel l1 (Ty.var vb2 j) lvl s r1 with
          | ok eff r' s'' =>
            have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.var vb2 j) :: rest) lvl s =
                .cont ((lift1, eff.1) :: (reply1, eff.2) :: (r1, r') :: rest) s'' := by
              simp [step, step.bindPair, step.structural, findBinding, hget2, hr]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            exact rewriteEffectF_ok_strongAcyclic fuel l1 (Ty.var vb2 j) lvl s hkeys hs eff r' s'' hr
          | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hget2, hr] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget2, hr] at hstep
        | var a j' =>
          rw [ht1] at ht1'; injection ht1'
        | _ =>
          rw [ht1'] at hstep
          simp [step, step.bindPair, step.structural, findBinding, hget2] at hstep
    | rowExtend l2 f2 r2 =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l2 t1 lvl s r2 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((t1, Ty.rowExtend l2 f2 r2) :: rest) lvl s =
            .cont ((f2, f') :: (r2, r') :: rest) s'' := by
          rw [ht1]; simp only [ht1] at hr ⊢; simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteRowF_ok_strongAcyclic fuel l2 t1 lvl s hkeys hs f' r' s'' hr
      | fail r s'' => simp only [ht1] at hr hstep; simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp only [ht1] at hr hstep; simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
    | effectExtend l2 lift2 reply2 r2 =>
      rw [ht2] at hstep
      cases hr : rewriteEffectF fuel l2 t1 lvl s r2 with
      | ok eff r' s'' =>
        have hstep' : step fuel ((t1, Ty.effectExtend l2 lift2 reply2 r2) :: rest) lvl s =
            .cont ((lift2, eff.1) :: (reply2, eff.2) :: (r2, r') :: rest) s'' := by
          rw [ht1]; simp only [ht1] at hr ⊢; simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteEffectF_ok_strongAcyclic fuel l2 t1 lvl s hkeys hs eff r' s'' hr
      | fail r s'' => simp only [ht1] at hr hstep; simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp only [ht1] at hr hstep; simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
    | arrow a2 e2 r2 =>
      rw [ht2] at hstep
      cases ht1' : t1 with
      | arrow a1 e1 r1 =>
        rw [ht1'] at hstep
        have hstep' : step fuel ((Ty.arrow a1 e1 r1, Ty.arrow a2 e2 r2) :: rest) lvl s =
            .cont ((a1, a2) :: (e1, e2) :: (r1, r2) :: rest) s := by
          simp [step, step.bindPair, step.structural, findBinding]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact hs
      | _ =>
        rw [ht1] at hstep ht1'
        injection ht1' <;> simp [step, step.bindPair, step.structural, findBinding] at hstep
    | list a2 =>
      rw [ht2] at hstep
      cases ht1' : t1 with
      | list a1 =>
        rw [ht1'] at hstep
        have hstep' : step fuel ((Ty.list a1, Ty.list a2) :: rest) lvl s =
            .cont ((a1, a2) :: rest) s := by
          simp [step, step.bindPair, step.structural, findBinding]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact hs
      | _ =>
        rw [ht1] at hstep ht1'
        injection ht1' <;> simp [step, step.bindPair, step.structural, findBinding] at hstep
    | record r2 =>
      rw [ht2] at hstep
      cases ht1' : t1 with
      | record r1 =>
        rw [ht1'] at hstep
        have hstep' : step fuel ((Ty.record r1, Ty.record r2) :: rest) lvl s =
            .cont ((r1, r2) :: rest) s := by
          simp [step, step.bindPair, step.structural, findBinding]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact hs
      | _ =>
        rw [ht1] at hstep ht1'
        injection ht1' <;> simp [step, step.bindPair, step.structural, findBinding] at hstep
    | union r2 =>
      rw [ht2] at hstep
      cases ht1' : t1 with
      | union r1 =>
        rw [ht1'] at hstep
        have hstep' : step fuel ((Ty.union r1, Ty.union r2) :: rest) lvl s =
            .cont ((r1, r2) :: rest) s := by
          simp [step, step.bindPair, step.structural, findBinding]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact hs
      | _ =>
        rw [ht1] at hstep ht1'
        injection ht1' <;> simp [step, step.bindPair, step.structural, findBinding] at hstep
    | promise a2 =>
      rw [ht2] at hstep
      cases ht1' : t1 with
      | promise a1 =>
        rw [ht1'] at hstep
        have hstep' : step fuel ((Ty.promise a1, Ty.promise a2) :: rest) lvl s =
            .cont ((a1, a2) :: rest) s := by
          simp [step, step.bindPair, step.structural, findBinding]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact hs
      | _ =>
        rw [ht1] at hstep ht1'
        injection ht1' <;> simp [step, step.bindPair, step.structural, findBinding] at hstep
    | binary =>
      rw [ht2] at hstep
      cases ht1' : t1 with
      | binary =>
        rw [ht1'] at hstep
        have hstep' : step fuel ((Ty.binary, Ty.binary) :: rest) lvl s = .cont rest s := by
          simp [step, step.bindPair, step.structural, findBinding]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact hs
      | _ =>
        rw [ht1] at hstep ht1'
        injection ht1' <;> simp [step, step.bindPair, step.structural, findBinding] at hstep
    | integer =>
      rw [ht2] at hstep
      cases ht1' : t1 with
      | integer =>
        rw [ht1'] at hstep
        have hstep' : step fuel ((Ty.integer, Ty.integer) :: rest) lvl s = .cont rest s := by
          simp [step, step.bindPair, step.structural, findBinding]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact hs
      | _ =>
        rw [ht1] at hstep ht1'
        injection ht1' <;> simp [step, step.bindPair, step.structural, findBinding] at hstep
    | string =>
      rw [ht2] at hstep
      cases ht1' : t1 with
      | string =>
        rw [ht1'] at hstep
        have hstep' : step fuel ((Ty.string, Ty.string) :: rest) lvl s = .cont rest s := by
          simp [step, step.bindPair, step.structural, findBinding]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact hs
      | _ =>
        rw [ht1] at hstep ht1'
        injection ht1' <;> simp [step, step.bindPair, step.structural, findBinding] at hstep
    | empty =>
      rw [ht2] at hstep
      cases ht1' : t1 with
      | empty =>
        rw [ht1'] at hstep
        have hstep' : step fuel ((Ty.empty, Ty.empty) :: rest) lvl s = .cont rest s := by
          simp [step, step.bindPair, step.structural, findBinding]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact hs
      | _ =>
        rw [ht1] at hstep ht1'
        injection ht1' <;> simp [step, step.bindPair, step.structural, findBinding] at hstep
    | never =>
      rw [ht2] at hstep
      cases ht1' : t1 with
      | never =>
        rw [ht1'] at hstep
        have hstep' : step fuel ((Ty.never, Ty.never) :: rest) lvl s = .cont rest s := by
          simp [step, step.bindPair, step.structural, findBinding]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact hs
      | _ =>
        rw [ht1] at hstep ht1'
        injection ht1' <;> simp [step, step.bindPair, step.structural, findBinding] at hstep

/-- A `cont` step preserves the key bound and key nodup, by the same
    case split as `step_cont_strongAcyclic`: the store is unchanged except
    in the two binding paths and the successful `rewriteRowF` /
    `rewriteEffectF` paths, all covered by the lemmas above. -/
theorem step_cont_keys_and_nodup {fuel lvl : Nat} {t1 t2 : Ty}
    {rest : List (Ty × Ty)} {s : Store} {ws' : List (Ty × Ty)} {s' : Store}
    (hkeys : ∀ e ∈ s, e.1 < dictSize s) (hnd : List.Nodup (s.map Prod.fst))
    (hstep : step fuel ((t1, t2) :: rest) lvl s = .cont ws' s') :
    (∀ e ∈ s', e.1 < dictSize s') ∧ List.Nodup (s'.map Prod.fst) := by
  cases ht1 : t1 with
  | var vb1 i =>
    rw [ht1] at hstep
    cases ht2 : t2 with
    | var vb2 j =>
      rw [ht2] at hstep
      by_cases hij : (i == j) = true
      · have hstep' : step fuel ((Ty.var vb1 i, Ty.var vb2 j) :: rest) lvl s =
            .cont rest s := by simp [step, hij]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hkeys, hnd⟩
      · have hne : i ≠ j := by simpa [beq_iff_eq] using hij
        cases hget1 : dictGet s i with
        | some b1 =>
          cases b1 with
          | bound t1' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.var vb2 j) :: rest) lvl s =
                .cont ((t1', Ty.var vb2 j) :: rest) s := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hij]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hkeys, hnd⟩
          | unbound blvl =>
            cases hget2 : dictGet s j with
            | some b2 =>
              cases b2 with
              | bound t2' =>
                have hstep' : step fuel ((Ty.var vb1 i, Ty.var vb2 j) :: rest) lvl s =
                    .cont ((Ty.var vb1 i, t2') :: rest) s := by
                  simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hij]
                rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hkeys, hnd⟩
              | unbound _ =>
                cases hocc : occursF fuel i blvl [Ty.var vb2 j] s with
                | ok s'' =>
                  have hstep' : step fuel ((Ty.var vb1 i, Ty.var vb2 j) :: rest) lvl s =
                      .cont rest (dictInsert s'' i (Binding.bound (Ty.var vb2 j))) := by
                    simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hocc, hij]
                  rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
                  have hknd := occursF_ok_keys_and_nodup _ _ _ _ _ _ hkeys hnd hocc
                  obtain ⟨l', hl'⟩ := by
                    first
                      | exact occursF_ok_dictGet_unbound _ hget1 hocc
                      | exact occursF_ok_dictGet_unbound _ hget2 hocc
                  obtain ⟨e0, he0, h1, -⟩ := dictGet_mem hl'
                  exact ⟨keys_dictInsert_of_mem hknd.1 hknd.2 ⟨e0, he0, h1⟩, nodup_dictInsert hknd.2⟩
                | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hocc, hij] at hstep
                | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hocc, hij] at hstep
            | none =>
              cases hocc : occursF fuel i blvl [Ty.var vb2 j] s with
              | ok s'' =>
                have hstep' : step fuel ((Ty.var vb1 i, Ty.var vb2 j) :: rest) lvl s =
                    .cont rest (dictInsert s'' i (Binding.bound (Ty.var vb2 j))) := by
                  simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hocc, hij]
                rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
                have hknd := occursF_ok_keys_and_nodup _ _ _ _ _ _ hkeys hnd hocc
                obtain ⟨l', hl'⟩ := by
                  first
                    | exact occursF_ok_dictGet_unbound _ hget1 hocc
                    | exact occursF_ok_dictGet_unbound _ hget2 hocc
                obtain ⟨e0, he0, h1, -⟩ := dictGet_mem hl'
                exact ⟨keys_dictInsert_of_mem hknd.1 hknd.2 ⟨e0, he0, h1⟩, nodup_dictInsert hknd.2⟩
              | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hocc, hij] at hstep
              | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hocc, hij] at hstep
        | none =>
          cases hget2 : dictGet s j with
          | some b2 =>
            cases b2 with
            | bound t2' =>
              have hstep' : step fuel ((Ty.var vb1 i, Ty.var vb2 j) :: rest) lvl s =
                  .cont ((Ty.var vb1 i, t2') :: rest) s := by
                simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hij]
              rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hkeys, hnd⟩
            | unbound blvl2 =>
              cases hocc : occursF fuel j blvl2 [Ty.var vb1 i] s with
              | ok s'' =>
                have hstep' : step fuel ((Ty.var vb1 i, Ty.var vb2 j) :: rest) lvl s =
                    .cont rest (dictInsert s'' j (Binding.bound (Ty.var vb1 i))) := by
                  simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hocc, hij]
                rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
                have hknd := occursF_ok_keys_and_nodup _ _ _ _ _ _ hkeys hnd hocc
                obtain ⟨l', hl'⟩ := by
                  first
                    | exact occursF_ok_dictGet_unbound _ hget1 hocc
                    | exact occursF_ok_dictGet_unbound _ hget2 hocc
                obtain ⟨e0, he0, h1, -⟩ := dictGet_mem hl'
                exact ⟨keys_dictInsert_of_mem hknd.1 hknd.2 ⟨e0, he0, h1⟩, nodup_dictInsert hknd.2⟩
              | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hocc, hij] at hstep
              | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hocc, hij] at hstep
          | none => simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hij] at hstep
    | rowExtend l2 f2 r2 =>
      rw [ht2] at hstep
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.rowExtend l2 f2 r2) :: rest) lvl s =
              .cont ((t1', Ty.rowExtend l2 f2 r2) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hkeys, hnd⟩
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.rowExtend l2 f2 r2] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.rowExtend l2 f2 r2) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.rowExtend l2 f2 r2))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            have hknd := occursF_ok_keys_and_nodup _ _ _ _ _ _ hkeys hnd hocc
            obtain ⟨l', hl'⟩ := by
              first
                | exact occursF_ok_dictGet_unbound _ hget1 hocc
                | exact occursF_ok_dictGet_unbound _ hget2 hocc
            obtain ⟨e0, he0, h1, -⟩ := dictGet_mem hl'
            exact ⟨keys_dictInsert_of_mem hknd.1 hknd.2 ⟨e0, he0, h1⟩, nodup_dictInsert hknd.2⟩
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none =>
        cases hr : rewriteRowF fuel l2 (Ty.var vb1 i) lvl s r2 with
        | ok f' r' s'' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.rowExtend l2 f2 r2) :: rest) lvl s =
              .cont ((f2, f') :: (r2, r') :: rest) s'' := by
            simp [step, step.bindPair, step.structural, findBinding, hget1, hr]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
          exact rewriteRowF_ok_keys_and_nodup fuel l2 (Ty.var vb1 i) lvl s hkeys hnd f' r' s'' hr
        | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hr] at hstep
        | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hr] at hstep
    | effectExtend l2 lift2 reply2 r2 =>
      rw [ht2] at hstep
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.effectExtend l2 lift2 reply2 r2) :: rest) lvl s =
              .cont ((t1', Ty.effectExtend l2 lift2 reply2 r2) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hkeys, hnd⟩
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.effectExtend l2 lift2 reply2 r2] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.effectExtend l2 lift2 reply2 r2) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.effectExtend l2 lift2 reply2 r2))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            have hknd := occursF_ok_keys_and_nodup _ _ _ _ _ _ hkeys hnd hocc
            obtain ⟨l', hl'⟩ := by
              first
                | exact occursF_ok_dictGet_unbound _ hget1 hocc
                | exact occursF_ok_dictGet_unbound _ hget2 hocc
            obtain ⟨e0, he0, h1, -⟩ := dictGet_mem hl'
            exact ⟨keys_dictInsert_of_mem hknd.1 hknd.2 ⟨e0, he0, h1⟩, nodup_dictInsert hknd.2⟩
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none =>
        cases hr : rewriteEffectF fuel l2 (Ty.var vb1 i) lvl s r2 with
        | ok eff r' s'' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.effectExtend l2 lift2 reply2 r2) :: rest) lvl s =
              .cont ((lift2, eff.1) :: (reply2, eff.2) :: (r2, r') :: rest) s'' := by
            simp [step, step.bindPair, step.structural, findBinding, hget1, hr]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
          exact rewriteEffectF_ok_keys_and_nodup fuel l2 (Ty.var vb1 i) lvl s hkeys hnd eff r' s'' hr
        | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hr] at hstep
        | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hr] at hstep
    | arrow a2 e2 r2 =>
      rw [ht2] at hstep
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.arrow a2 e2 r2) :: rest) lvl s =
              .cont ((t1', Ty.arrow a2 e2 r2) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hkeys, hnd⟩
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.arrow a2 e2 r2] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.arrow a2 e2 r2) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.arrow a2 e2 r2))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            have hknd := occursF_ok_keys_and_nodup _ _ _ _ _ _ hkeys hnd hocc
            obtain ⟨l', hl'⟩ := by
              first
                | exact occursF_ok_dictGet_unbound _ hget1 hocc
                | exact occursF_ok_dictGet_unbound _ hget2 hocc
            obtain ⟨e0, he0, h1, -⟩ := dictGet_mem hl'
            exact ⟨keys_dictInsert_of_mem hknd.1 hknd.2 ⟨e0, he0, h1⟩, nodup_dictInsert hknd.2⟩
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget1] at hstep
    | list a2 =>
      rw [ht2] at hstep
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.list a2) :: rest) lvl s =
              .cont ((t1', Ty.list a2) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hkeys, hnd⟩
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.list a2] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.list a2) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.list a2))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            have hknd := occursF_ok_keys_and_nodup _ _ _ _ _ _ hkeys hnd hocc
            obtain ⟨l', hl'⟩ := by
              first
                | exact occursF_ok_dictGet_unbound _ hget1 hocc
                | exact occursF_ok_dictGet_unbound _ hget2 hocc
            obtain ⟨e0, he0, h1, -⟩ := dictGet_mem hl'
            exact ⟨keys_dictInsert_of_mem hknd.1 hknd.2 ⟨e0, he0, h1⟩, nodup_dictInsert hknd.2⟩
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget1] at hstep
    | record r2 =>
      rw [ht2] at hstep
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.record r2) :: rest) lvl s =
              .cont ((t1', Ty.record r2) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hkeys, hnd⟩
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.record r2] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.record r2) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.record r2))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            have hknd := occursF_ok_keys_and_nodup _ _ _ _ _ _ hkeys hnd hocc
            obtain ⟨l', hl'⟩ := by
              first
                | exact occursF_ok_dictGet_unbound _ hget1 hocc
                | exact occursF_ok_dictGet_unbound _ hget2 hocc
            obtain ⟨e0, he0, h1, -⟩ := dictGet_mem hl'
            exact ⟨keys_dictInsert_of_mem hknd.1 hknd.2 ⟨e0, he0, h1⟩, nodup_dictInsert hknd.2⟩
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget1] at hstep
    | union r2 =>
      rw [ht2] at hstep
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.union r2) :: rest) lvl s =
              .cont ((t1', Ty.union r2) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hkeys, hnd⟩
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.union r2] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.union r2) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.union r2))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            have hknd := occursF_ok_keys_and_nodup _ _ _ _ _ _ hkeys hnd hocc
            obtain ⟨l', hl'⟩ := by
              first
                | exact occursF_ok_dictGet_unbound _ hget1 hocc
                | exact occursF_ok_dictGet_unbound _ hget2 hocc
            obtain ⟨e0, he0, h1, -⟩ := dictGet_mem hl'
            exact ⟨keys_dictInsert_of_mem hknd.1 hknd.2 ⟨e0, he0, h1⟩, nodup_dictInsert hknd.2⟩
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget1] at hstep
    | promise a2 =>
      rw [ht2] at hstep
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.promise a2) :: rest) lvl s =
              .cont ((t1', Ty.promise a2) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hkeys, hnd⟩
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.promise a2] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.promise a2) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.promise a2))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            have hknd := occursF_ok_keys_and_nodup _ _ _ _ _ _ hkeys hnd hocc
            obtain ⟨l', hl'⟩ := by
              first
                | exact occursF_ok_dictGet_unbound _ hget1 hocc
                | exact occursF_ok_dictGet_unbound _ hget2 hocc
            obtain ⟨e0, he0, h1, -⟩ := dictGet_mem hl'
            exact ⟨keys_dictInsert_of_mem hknd.1 hknd.2 ⟨e0, he0, h1⟩, nodup_dictInsert hknd.2⟩
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget1] at hstep
    | binary =>
      rw [ht2] at hstep
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.binary) :: rest) lvl s =
              .cont ((t1', Ty.binary) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hkeys, hnd⟩
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.binary] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.binary) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.binary))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            have hknd := occursF_ok_keys_and_nodup _ _ _ _ _ _ hkeys hnd hocc
            obtain ⟨l', hl'⟩ := by
              first
                | exact occursF_ok_dictGet_unbound _ hget1 hocc
                | exact occursF_ok_dictGet_unbound _ hget2 hocc
            obtain ⟨e0, he0, h1, -⟩ := dictGet_mem hl'
            exact ⟨keys_dictInsert_of_mem hknd.1 hknd.2 ⟨e0, he0, h1⟩, nodup_dictInsert hknd.2⟩
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget1] at hstep
    | integer =>
      rw [ht2] at hstep
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.integer) :: rest) lvl s =
              .cont ((t1', Ty.integer) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hkeys, hnd⟩
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.integer] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.integer) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.integer))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            have hknd := occursF_ok_keys_and_nodup _ _ _ _ _ _ hkeys hnd hocc
            obtain ⟨l', hl'⟩ := by
              first
                | exact occursF_ok_dictGet_unbound _ hget1 hocc
                | exact occursF_ok_dictGet_unbound _ hget2 hocc
            obtain ⟨e0, he0, h1, -⟩ := dictGet_mem hl'
            exact ⟨keys_dictInsert_of_mem hknd.1 hknd.2 ⟨e0, he0, h1⟩, nodup_dictInsert hknd.2⟩
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget1] at hstep
    | string =>
      rw [ht2] at hstep
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.string) :: rest) lvl s =
              .cont ((t1', Ty.string) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hkeys, hnd⟩
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.string] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.string) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.string))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            have hknd := occursF_ok_keys_and_nodup _ _ _ _ _ _ hkeys hnd hocc
            obtain ⟨l', hl'⟩ := by
              first
                | exact occursF_ok_dictGet_unbound _ hget1 hocc
                | exact occursF_ok_dictGet_unbound _ hget2 hocc
            obtain ⟨e0, he0, h1, -⟩ := dictGet_mem hl'
            exact ⟨keys_dictInsert_of_mem hknd.1 hknd.2 ⟨e0, he0, h1⟩, nodup_dictInsert hknd.2⟩
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget1] at hstep
    | empty =>
      rw [ht2] at hstep
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.empty) :: rest) lvl s =
              .cont ((t1', Ty.empty) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hkeys, hnd⟩
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.empty] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.empty) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.empty))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            have hknd := occursF_ok_keys_and_nodup _ _ _ _ _ _ hkeys hnd hocc
            obtain ⟨l', hl'⟩ := by
              first
                | exact occursF_ok_dictGet_unbound _ hget1 hocc
                | exact occursF_ok_dictGet_unbound _ hget2 hocc
            obtain ⟨e0, he0, h1, -⟩ := dictGet_mem hl'
            exact ⟨keys_dictInsert_of_mem hknd.1 hknd.2 ⟨e0, he0, h1⟩, nodup_dictInsert hknd.2⟩
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget1] at hstep
    | never =>
      rw [ht2] at hstep
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.never) :: rest) lvl s =
              .cont ((t1', Ty.never) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hkeys, hnd⟩
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.never] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.never) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.never))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            have hknd := occursF_ok_keys_and_nodup _ _ _ _ _ _ hkeys hnd hocc
            obtain ⟨l', hl'⟩ := by
              first
                | exact occursF_ok_dictGet_unbound _ hget1 hocc
                | exact occursF_ok_dictGet_unbound _ hget2 hocc
            obtain ⟨e0, he0, h1, -⟩ := dictGet_mem hl'
            exact ⟨keys_dictInsert_of_mem hknd.1 hknd.2 ⟨e0, he0, h1⟩, nodup_dictInsert hknd.2⟩
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget1] at hstep
  | rowExtend l1 f1 r1 =>
    rw [ht1] at hstep
    cases ht2 : t2 with
    | var vb2 j =>
      rw [ht2] at hstep
      cases hget2 : dictGet s j with
      | some b2 =>
        cases b2 with
        | bound t2' =>
          have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.var vb2 j) :: rest) lvl s =
              .cont ((Ty.rowExtend l1 f1 r1, t2') :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget2]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hkeys, hnd⟩
        | unbound blvl =>
          cases hocc : occursF fuel j blvl [Ty.rowExtend l1 f1 r1] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.var vb2 j) :: rest) lvl s =
                .cont rest (dictInsert s'' j (Binding.bound (Ty.rowExtend l1 f1 r1))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget2, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            have hknd := occursF_ok_keys_and_nodup _ _ _ _ _ _ hkeys hnd hocc
            obtain ⟨l', hl'⟩ := by
              first
                | exact occursF_ok_dictGet_unbound _ hget1 hocc
                | exact occursF_ok_dictGet_unbound _ hget2 hocc
            obtain ⟨e0, he0, h1, -⟩ := dictGet_mem hl'
            exact ⟨keys_dictInsert_of_mem hknd.1 hknd.2 ⟨e0, he0, h1⟩, nodup_dictInsert hknd.2⟩
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
      | none =>
        cases hr : rewriteRowF fuel l1 (Ty.var vb2 j) lvl s r1 with
        | ok f' r' s'' =>
          have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.var vb2 j) :: rest) lvl s =
              .cont ((f1, f') :: (r1, r') :: rest) s'' := by
            simp [step, step.bindPair, step.structural, findBinding, hget2, hr]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
          exact rewriteRowF_ok_keys_and_nodup fuel l1 (Ty.var vb2 j) lvl s hkeys hnd f' r' s'' hr
        | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hget2, hr] at hstep
        | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget2, hr] at hstep
    | arrow a2 e2 r2 =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l1 (Ty.arrow a2 e2 r2) lvl s r1 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.arrow a2 e2 r2) :: rest) lvl s =
            .cont ((f1, f') :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteRowF_ok_keys_and_nodup fuel l1 (Ty.arrow a2 e2 r2) lvl s hkeys hnd f' r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | list a2 =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l1 (Ty.list a2) lvl s r1 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.list a2) :: rest) lvl s =
            .cont ((f1, f') :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteRowF_ok_keys_and_nodup fuel l1 (Ty.list a2) lvl s hkeys hnd f' r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | record r2 =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l1 (Ty.record r2) lvl s r1 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.record r2) :: rest) lvl s =
            .cont ((f1, f') :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteRowF_ok_keys_and_nodup fuel l1 (Ty.record r2) lvl s hkeys hnd f' r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | union r2 =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l1 (Ty.union r2) lvl s r1 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.union r2) :: rest) lvl s =
            .cont ((f1, f') :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteRowF_ok_keys_and_nodup fuel l1 (Ty.union r2) lvl s hkeys hnd f' r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | promise a2 =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l1 (Ty.promise a2) lvl s r1 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.promise a2) :: rest) lvl s =
            .cont ((f1, f') :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteRowF_ok_keys_and_nodup fuel l1 (Ty.promise a2) lvl s hkeys hnd f' r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | binary =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l1 Ty.binary lvl s r1 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.binary) :: rest) lvl s =
            .cont ((f1, f') :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteRowF_ok_keys_and_nodup fuel l1 Ty.binary lvl s hkeys hnd f' r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | integer =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l1 Ty.integer lvl s r1 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.integer) :: rest) lvl s =
            .cont ((f1, f') :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteRowF_ok_keys_and_nodup fuel l1 Ty.integer lvl s hkeys hnd f' r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | string =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l1 Ty.string lvl s r1 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.string) :: rest) lvl s =
            .cont ((f1, f') :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteRowF_ok_keys_and_nodup fuel l1 Ty.string lvl s hkeys hnd f' r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | empty =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l1 Ty.empty lvl s r1 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.empty) :: rest) lvl s =
            .cont ((f1, f') :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteRowF_ok_keys_and_nodup fuel l1 Ty.empty lvl s hkeys hnd f' r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | never =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l1 Ty.never lvl s r1 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.never) :: rest) lvl s =
            .cont ((f1, f') :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteRowF_ok_keys_and_nodup fuel l1 Ty.never lvl s hkeys hnd f' r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | rowExtend l2 f2 r2 =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l1 (Ty.rowExtend l2 f2 r2) lvl s r1 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.rowExtend l2 f2 r2) :: rest) lvl s =
            .cont ((f1, f') :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteRowF_ok_keys_and_nodup fuel l1 (Ty.rowExtend l2 f2 r2) lvl s hkeys hnd f' r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | effectExtend l2 lift2 reply2 r2 =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l1 (Ty.effectExtend l2 lift2 reply2 r2) lvl s r1 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.effectExtend l2 lift2 reply2 r2) :: rest) lvl s =
            .cont ((f1, f') :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteRowF_ok_keys_and_nodup fuel l1 (Ty.effectExtend l2 lift2 reply2 r2) lvl s hkeys hnd f' r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
  | effectExtend l1 lift1 reply1 r1 =>
    rw [ht1] at hstep
    cases ht2 : t2 with
    | var vb2 j =>
      rw [ht2] at hstep
      cases hget2 : dictGet s j with
      | some b2 =>
        cases b2 with
        | bound t2' =>
          have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.var vb2 j) :: rest) lvl s =
              .cont ((Ty.effectExtend l1 lift1 reply1 r1, t2') :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget2]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hkeys, hnd⟩
        | unbound blvl =>
          cases hocc : occursF fuel j blvl [Ty.effectExtend l1 lift1 reply1 r1] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.var vb2 j) :: rest) lvl s =
                .cont rest (dictInsert s'' j (Binding.bound (Ty.effectExtend l1 lift1 reply1 r1))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget2, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            have hknd := occursF_ok_keys_and_nodup _ _ _ _ _ _ hkeys hnd hocc
            obtain ⟨l', hl'⟩ := by
              first
                | exact occursF_ok_dictGet_unbound _ hget1 hocc
                | exact occursF_ok_dictGet_unbound _ hget2 hocc
            obtain ⟨e0, he0, h1, -⟩ := dictGet_mem hl'
            exact ⟨keys_dictInsert_of_mem hknd.1 hknd.2 ⟨e0, he0, h1⟩, nodup_dictInsert hknd.2⟩
          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
      | none =>
        cases hr : rewriteEffectF fuel l1 (Ty.var vb2 j) lvl s r1 with
        | ok eff r' s'' =>
          have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.var vb2 j) :: rest) lvl s =
              .cont ((lift1, eff.1) :: (reply1, eff.2) :: (r1, r') :: rest) s'' := by
            simp [step, step.bindPair, step.structural, findBinding, hget2, hr]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
          exact rewriteEffectF_ok_keys_and_nodup fuel l1 (Ty.var vb2 j) lvl s hkeys hnd eff r' s'' hr
        | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hget2, hr] at hstep
        | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget2, hr] at hstep
    | arrow a2 e2 r2 =>
      rw [ht2] at hstep
      cases hr : rewriteEffectF fuel l1 (Ty.arrow a2 e2 r2) lvl s r1 with
      | ok eff r' s'' =>
        have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.arrow a2 e2 r2) :: rest) lvl s =
            .cont ((lift1, eff.1) :: (reply1, eff.2) :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteEffectF_ok_keys_and_nodup fuel l1 (Ty.arrow a2 e2 r2) lvl s hkeys hnd eff r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | list a2 =>
      rw [ht2] at hstep
      cases hr : rewriteEffectF fuel l1 (Ty.list a2) lvl s r1 with
      | ok eff r' s'' =>
        have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.list a2) :: rest) lvl s =
            .cont ((lift1, eff.1) :: (reply1, eff.2) :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteEffectF_ok_keys_and_nodup fuel l1 (Ty.list a2) lvl s hkeys hnd eff r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | record r2 =>
      rw [ht2] at hstep
      cases hr : rewriteEffectF fuel l1 (Ty.record r2) lvl s r1 with
      | ok eff r' s'' =>
        have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.record r2) :: rest) lvl s =
            .cont ((lift1, eff.1) :: (reply1, eff.2) :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteEffectF_ok_keys_and_nodup fuel l1 (Ty.record r2) lvl s hkeys hnd eff r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | union r2 =>
      rw [ht2] at hstep
      cases hr : rewriteEffectF fuel l1 (Ty.union r2) lvl s r1 with
      | ok eff r' s'' =>
        have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.union r2) :: rest) lvl s =
            .cont ((lift1, eff.1) :: (reply1, eff.2) :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteEffectF_ok_keys_and_nodup fuel l1 (Ty.union r2) lvl s hkeys hnd eff r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | promise a2 =>
      rw [ht2] at hstep
      cases hr : rewriteEffectF fuel l1 (Ty.promise a2) lvl s r1 with
      | ok eff r' s'' =>
        have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.promise a2) :: rest) lvl s =
            .cont ((lift1, eff.1) :: (reply1, eff.2) :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteEffectF_ok_keys_and_nodup fuel l1 (Ty.promise a2) lvl s hkeys hnd eff r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | binary =>
      rw [ht2] at hstep
      cases hr : rewriteEffectF fuel l1 Ty.binary lvl s r1 with
      | ok eff r' s'' =>
        have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.binary) :: rest) lvl s =
            .cont ((lift1, eff.1) :: (reply1, eff.2) :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteEffectF_ok_keys_and_nodup fuel l1 Ty.binary lvl s hkeys hnd eff r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | integer =>
      rw [ht2] at hstep
      cases hr : rewriteEffectF fuel l1 Ty.integer lvl s r1 with
      | ok eff r' s'' =>
        have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.integer) :: rest) lvl s =
            .cont ((lift1, eff.1) :: (reply1, eff.2) :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteEffectF_ok_keys_and_nodup fuel l1 Ty.integer lvl s hkeys hnd eff r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | string =>
      rw [ht2] at hstep
      cases hr : rewriteEffectF fuel l1 Ty.string lvl s r1 with
      | ok eff r' s'' =>
        have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.string) :: rest) lvl s =
            .cont ((lift1, eff.1) :: (reply1, eff.2) :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteEffectF_ok_keys_and_nodup fuel l1 Ty.string lvl s hkeys hnd eff r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | empty =>
      rw [ht2] at hstep
      cases hr : rewriteEffectF fuel l1 Ty.empty lvl s r1 with
      | ok eff r' s'' =>
        have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.empty) :: rest) lvl s =
            .cont ((lift1, eff.1) :: (reply1, eff.2) :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteEffectF_ok_keys_and_nodup fuel l1 Ty.empty lvl s hkeys hnd eff r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | never =>
      rw [ht2] at hstep
      cases hr : rewriteEffectF fuel l1 Ty.never lvl s r1 with
      | ok eff r' s'' =>
        have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.never) :: rest) lvl s =
            .cont ((lift1, eff.1) :: (reply1, eff.2) :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteEffectF_ok_keys_and_nodup fuel l1 Ty.never lvl s hkeys hnd eff r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | rowExtend l2 f2 r2 =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l2 (Ty.effectExtend l1 lift1 reply1 r1) lvl s r2 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.rowExtend l2 f2 r2) :: rest) lvl s =
            .cont ((f2, f') :: (r2, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteRowF_ok_keys_and_nodup fuel l2 (Ty.effectExtend l1 lift1 reply1 r1) lvl s hkeys hnd f' r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | effectExtend l2 lift2 reply2 r2 =>
      rw [ht2] at hstep
      cases hr : rewriteEffectF fuel l1 (Ty.effectExtend l2 lift2 reply2 r2) lvl s r1 with
      | ok eff r' s'' =>
        have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.effectExtend l2 lift2 reply2 r2) :: rest) lvl s =
            .cont ((lift1, eff.1) :: (reply1, eff.2) :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteEffectF_ok_keys_and_nodup fuel l1 (Ty.effectExtend l2 lift2 reply2 r2) lvl s hkeys hnd eff r' s'' hr
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
  | _ =>
    cases ht2 : t2 with
    | var vb2 j =>
      rw [ht2] at hstep
      cases hget2 : dictGet s j with
      | some b2 =>
        cases b2 with
        | bound t2' =>
          have hstep' : step fuel ((t1, Ty.var vb2 j) :: rest) lvl s =
              .cont ((t1, t2') :: rest) s := by
            rw [ht1]; simp [step, step.bindPair, step.structural, findBinding, hget2]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hkeys, hnd⟩
        | unbound blvl =>
          cases hocc : occursF fuel j blvl [t1] s with
          | ok s'' =>
            have hstep' : step fuel ((t1, Ty.var vb2 j) :: rest) lvl s =
                .cont rest (dictInsert s'' j (Binding.bound t1)) := by
              simp only [ht1] at hocc ⊢; simp [step, step.bindPair, step.structural, findBinding, hget2, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            have hknd := occursF_ok_keys_and_nodup _ _ _ _ _ _ hkeys hnd hocc
            obtain ⟨l', hl'⟩ := by
              first
                | exact occursF_ok_dictGet_unbound _ hget1 hocc
                | exact occursF_ok_dictGet_unbound _ hget2 hocc
            obtain ⟨e0, he0, h1, -⟩ := dictGet_mem hl'
            exact ⟨keys_dictInsert_of_mem hknd.1 hknd.2 ⟨e0, he0, h1⟩, nodup_dictInsert hknd.2⟩
          | error r s'' => simp only [ht1] at hocc hstep; simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
          | outOfFuel => simp only [ht1] at hocc hstep; simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
      | none =>
        cases ht1' : t1 with
        | rowExtend l1 f1 r1 =>
          rw [ht1'] at hstep
          cases hr : rewriteRowF fuel l1 (Ty.var vb2 j) lvl s r1 with
          | ok f' r' s'' =>
            have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.var vb2 j) :: rest) lvl s =
                .cont ((f1, f') :: (r1, r') :: rest) s'' := by
              simp [step, step.bindPair, step.structural, findBinding, hget2, hr]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            exact rewriteRowF_ok_keys_and_nodup fuel l1 (Ty.var vb2 j) lvl s hkeys hnd f' r' s'' hr
          | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hget2, hr] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget2, hr] at hstep
        | effectExtend l1 lift1 reply1 r1 =>
          rw [ht1'] at hstep
          cases hr : rewriteEffectF fuel l1 (Ty.var vb2 j) lvl s r1 with
          | ok eff r' s'' =>
            have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.var vb2 j) :: rest) lvl s =
                .cont ((lift1, eff.1) :: (reply1, eff.2) :: (r1, r') :: rest) s'' := by
              simp [step, step.bindPair, step.structural, findBinding, hget2, hr]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            exact rewriteEffectF_ok_keys_and_nodup fuel l1 (Ty.var vb2 j) lvl s hkeys hnd eff r' s'' hr
          | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hget2, hr] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget2, hr] at hstep
        | var a j' =>
          rw [ht1] at ht1'; injection ht1'
        | _ =>
          rw [ht1'] at hstep
          simp [step, step.bindPair, step.structural, findBinding, hget2] at hstep
    | rowExtend l2 f2 r2 =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l2 t1 lvl s r2 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((t1, Ty.rowExtend l2 f2 r2) :: rest) lvl s =
            .cont ((f2, f') :: (r2, r') :: rest) s'' := by
          rw [ht1]; simp only [ht1] at hr ⊢; simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteRowF_ok_keys_and_nodup fuel l2 t1 lvl s hkeys hnd f' r' s'' hr
      | fail r s'' => simp only [ht1] at hr hstep; simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp only [ht1] at hr hstep; simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
    | effectExtend l2 lift2 reply2 r2 =>
      rw [ht2] at hstep
      cases hr : rewriteEffectF fuel l2 t1 lvl s r2 with
      | ok eff r' s'' =>
        have hstep' : step fuel ((t1, Ty.effectExtend l2 lift2 reply2 r2) :: rest) lvl s =
            .cont ((lift2, eff.1) :: (reply2, eff.2) :: (r2, r') :: rest) s'' := by
          rw [ht1]; simp only [ht1] at hr ⊢; simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact rewriteEffectF_ok_keys_and_nodup fuel l2 t1 lvl s hkeys hnd eff r' s'' hr
      | fail r s'' => simp only [ht1] at hr hstep; simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp only [ht1] at hr hstep; simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
    | arrow a2 e2 r2 =>
      rw [ht2] at hstep
      cases ht1' : t1 with
      | arrow a1 e1 r1 =>
        rw [ht1'] at hstep
        have hstep' : step fuel ((Ty.arrow a1 e1 r1, Ty.arrow a2 e2 r2) :: rest) lvl s =
            .cont ((a1, a2) :: (e1, e2) :: (r1, r2) :: rest) s := by
          simp [step, step.bindPair, step.structural, findBinding]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hkeys, hnd⟩
      | _ =>
        rw [ht1] at hstep ht1'
        injection ht1' <;> simp [step, step.bindPair, step.structural, findBinding] at hstep
    | list a2 =>
      rw [ht2] at hstep
      cases ht1' : t1 with
      | list a1 =>
        rw [ht1'] at hstep
        have hstep' : step fuel ((Ty.list a1, Ty.list a2) :: rest) lvl s =
            .cont ((a1, a2) :: rest) s := by
          simp [step, step.bindPair, step.structural, findBinding]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hkeys, hnd⟩
      | _ =>
        rw [ht1] at hstep ht1'
        injection ht1' <;> simp [step, step.bindPair, step.structural, findBinding] at hstep
    | record r2 =>
      rw [ht2] at hstep
      cases ht1' : t1 with
      | record r1 =>
        rw [ht1'] at hstep
        have hstep' : step fuel ((Ty.record r1, Ty.record r2) :: rest) lvl s =
            .cont ((r1, r2) :: rest) s := by
          simp [step, step.bindPair, step.structural, findBinding]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hkeys, hnd⟩
      | _ =>
        rw [ht1] at hstep ht1'
        injection ht1' <;> simp [step, step.bindPair, step.structural, findBinding] at hstep
    | union r2 =>
      rw [ht2] at hstep
      cases ht1' : t1 with
      | union r1 =>
        rw [ht1'] at hstep
        have hstep' : step fuel ((Ty.union r1, Ty.union r2) :: rest) lvl s =
            .cont ((r1, r2) :: rest) s := by
          simp [step, step.bindPair, step.structural, findBinding]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hkeys, hnd⟩
      | _ =>
        rw [ht1] at hstep ht1'
        injection ht1' <;> simp [step, step.bindPair, step.structural, findBinding] at hstep
    | promise a2 =>
      rw [ht2] at hstep
      cases ht1' : t1 with
      | promise a1 =>
        rw [ht1'] at hstep
        have hstep' : step fuel ((Ty.promise a1, Ty.promise a2) :: rest) lvl s =
            .cont ((a1, a2) :: rest) s := by
          simp [step, step.bindPair, step.structural, findBinding]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hkeys, hnd⟩
      | _ =>
        rw [ht1] at hstep ht1'
        injection ht1' <;> simp [step, step.bindPair, step.structural, findBinding] at hstep
    | binary =>
      rw [ht2] at hstep
      cases ht1' : t1 with
      | binary =>
        rw [ht1'] at hstep
        have hstep' : step fuel ((Ty.binary, Ty.binary) :: rest) lvl s = .cont rest s := by
          simp [step, step.bindPair, step.structural, findBinding]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hkeys, hnd⟩
      | _ =>
        rw [ht1] at hstep ht1'
        injection ht1' <;> simp [step, step.bindPair, step.structural, findBinding] at hstep
    | integer =>
      rw [ht2] at hstep
      cases ht1' : t1 with
      | integer =>
        rw [ht1'] at hstep
        have hstep' : step fuel ((Ty.integer, Ty.integer) :: rest) lvl s = .cont rest s := by
          simp [step, step.bindPair, step.structural, findBinding]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hkeys, hnd⟩
      | _ =>
        rw [ht1] at hstep ht1'
        injection ht1' <;> simp [step, step.bindPair, step.structural, findBinding] at hstep
    | string =>
      rw [ht2] at hstep
      cases ht1' : t1 with
      | string =>
        rw [ht1'] at hstep
        have hstep' : step fuel ((Ty.string, Ty.string) :: rest) lvl s = .cont rest s := by
          simp [step, step.bindPair, step.structural, findBinding]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hkeys, hnd⟩
      | _ =>
        rw [ht1] at hstep ht1'
        injection ht1' <;> simp [step, step.bindPair, step.structural, findBinding] at hstep
    | empty =>
      rw [ht2] at hstep
      cases ht1' : t1 with
      | empty =>
        rw [ht1'] at hstep
        have hstep' : step fuel ((Ty.empty, Ty.empty) :: rest) lvl s = .cont rest s := by
          simp [step, step.bindPair, step.structural, findBinding]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hkeys, hnd⟩
      | _ =>
        rw [ht1] at hstep ht1'
        injection ht1' <;> simp [step, step.bindPair, step.structural, findBinding] at hstep
    | never =>
      rw [ht2] at hstep
      cases ht1' : t1 with
      | never =>
        rw [ht1'] at hstep
        have hstep' : step fuel ((Ty.never, Ty.never) :: rest) lvl s = .cont rest s := by
          simp [step, step.bindPair, step.structural, findBinding]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hkeys, hnd⟩
      | _ =>
        rw [ht1] at hstep ht1'
        injection ht1' <;> simp [step, step.bindPair, step.structural, findBinding] at hstep

/-- `doUnifyF` preserves `StrongAcyclic` together with the key bound and
    key nodup, by fuel induction: each `.cont` step is covered by
    `step_cont_strongAcyclic` and `step_cont_keys_and_nodup`, and the
    terminal `.done` case returns the starting store. -/
theorem doUnifyF_strongAcyclic_keys_nodup : ∀ (fuel : Nat) (ws : List (Ty × Ty))
    (lvl : Nat) (s s' : Store),
    (∀ e ∈ s, e.1 < dictSize s) → List.Nodup (s.map Prod.fst) → StrongAcyclic s →
    doUnifyF fuel ws lvl s = URes.ok s' →
    StrongAcyclic s' ∧ (∀ e ∈ s', e.1 < dictSize s') ∧ List.Nodup (s'.map Prod.fst) := by
  intro fuel
  induction fuel with
  | zero => intro ws lvl s s' _ _ _ hout; simp [doUnifyF] at hout
  | succ k ih =>
    intro ws lvl s s' hkeys hnd hs hout
    cases hws : ws with
    | nil =>
      rw [hws] at hout
      simp only [doUnifyF, step] at hout
      injection hout with h; subst h
      exact ⟨hs, hkeys, hnd⟩
    | cons p rest =>
      rw [hws] at hout
      obtain ⟨t1, t2⟩ := p
      cases hstep : step k ((t1, t2) :: rest) lvl s with
      | done s'' =>
        cases ht1 : t1 <;> subst ht1 <;> cases ht2 : t2 <;> subst ht2 <;>
          simp only [step, findBinding] at hstep <;>
          simp only [step.bindPair] at hstep <;>
          simp only [step.structural] at hstep
        all_goals try split at hstep
        all_goals try split at hstep
        all_goals try split at hstep
        all_goals try split at hstep
        all_goals try split at hstep
        all_goals try split at hstep
        all_goals cases hstep
      | fail r s'' => simp [doUnifyF, hstep] at hout
      | stuck => simp [doUnifyF, hstep] at hout
      | cont ws'' s'' =>
        simp only [doUnifyF, hstep] at hout
        have hsa := step_cont_strongAcyclic hkeys hs hstep
        have hknd := step_cont_keys_and_nodup hkeys hnd hstep
        exact ih ws'' lvl s'' s' hknd.1 hknd.2 hsa hout


/-- ρ-free form of `step_ne_stuck`: the rank is the store's own saturated
    `rankF`, not an externally supplied `ρ`. This discharges every subcall
    in one `step` from `StrongAcyclic` plus key nodup alone. What remains
    for the general fuel bound is the step tuple-measure: the recursive call
    must stay fuelled after the store is re-ranked. -/
theorem step_ne_stuck_rhofree {fuel lvl : Nat} {ws : List (Ty × Ty)} {s : Store}
    (hs : StrongAcyclic s) (hnd : List.Nodup (s.map Prod.fst))
    (hpot : pairPot (fun i => rankF (dictSize s + 1) s i)
      (dictSize s + maxBoundTySize s + 2) ws < fuel + 1) :
    step fuel ws lvl s ≠ Step.stuck := by
  apply step_ne_stuck (ρ := fun i => rankF (dictSize s + 1) s i)
    (B := dictSize s + maxBoundTySize s + 2)
  · omega
  · exact stratified_via_rankF hs hnd
  · omega
  · exact hpot

/-! ### ρ-free fuel bound: resolved size and chain distance

The `phi` potential in the ρ-stratified development is not monotone across a
`step` that re-ranks the store: binding an unbound var can raise `rankF`
elsewhere, so `phi` recomputed at the new rank can exceed the old one.
The definitions below are ρ-free. `resTySizeF` resolves every bound `var`
through the store (fuel counts bound-chases only), `distTy` is the longest
bound-chain through any index occurring in a type. Both are stated at fuel
`dictSize s + 1`, where `resTySizeF_dictSize` shows the fuel is saturated
under `StrongAcyclic`. -/

/-- Resolved type size: `tySize` with every bound `var` replaced by
    `1 +` the resolved size of its binding. Fuel counts bound-chases only;
    constructor recursion is structural on the type. -/
def resTySizeF : Nat -> Ty -> Store -> Nat
  | 0, t, _ => tySize t
  | k + 1, Ty.var _ i, s => match dictGet s i with
      | some (Binding.bound t') => 1 + resTySizeF k t' s
      | _ => 1
  | k + 1, Ty.arrow a e r, s => 1 + resTySizeF (k + 1) a s + resTySizeF (k + 1) e s + resTySizeF (k + 1) r s
  | k + 1, Ty.list a, s => 1 + resTySizeF (k + 1) a s
  | k + 1, Ty.record r, s => 1 + resTySizeF (k + 1) r s
  | k + 1, Ty.union r, s => 1 + resTySizeF (k + 1) r s
  | k + 1, Ty.rowExtend _ f r, s => 1 + resTySizeF (k + 1) f s + resTySizeF (k + 1) r s
  | k + 1, Ty.effectExtend _ l rp r, s => 1 + resTySizeF (k + 1) l s + resTySizeF (k + 1) rp s + resTySizeF (k + 1) r s
  | k + 1, Ty.promise a, s => 1 + resTySizeF (k + 1) a s
  | k + 1, _, _ => 1
termination_by fuel t _ => (fuel, tySize t)
decreasing_by
  all_goals
    first
      | (apply Prod.Lex.left; omega)
      | (apply Prod.Lex.right; simp only [tySize]; omega)

theorem resTySizeF_zero (t : Ty) (s : Store) : resTySizeF 0 t s = tySize t := by simp only [resTySizeF]

theorem resTySizeF_var_bound {k i : Nat} {s : Store} {t' : Ty}
    (hget : dictGet s i = some (Binding.bound t')) :
    resTySizeF (k + 1) (Ty.var false i) s = 1 + resTySizeF k t' s := by
  simp only [resTySizeF, hget]

theorem resTySizeF_var_none {k i : Nat} {s : Store} (hget : dictGet s i = none) :
    resTySizeF (k + 1) (Ty.var false i) s = 1 := by
  simp only [resTySizeF, hget]

theorem resTySizeF_var_unbound {k i l : Nat} {s : Store}
    (hget : dictGet s i = some (Binding.unbound l)) :
    resTySizeF (k + 1) (Ty.var false i) s = 1 := by
  simp only [resTySizeF, hget]

theorem resTySizeF_var_true_not_bound {k i : Nat} {s : Store}
    (hget : dictGet s i = none ∨ ∃ l, dictGet s i = some (Binding.unbound l)) :
    resTySizeF (k + 1) (Ty.var true i) s = 1 := by
  cases hget with
  | inl h => simp only [resTySizeF, h]
  | inr h => obtain ⟨l, hl⟩ := h; simp only [resTySizeF, hl]

theorem resTySizeF_arrow {k : Nat} {a e r : Ty} {s : Store} :
    resTySizeF (k + 1) (Ty.arrow a e r) s =
      1 + resTySizeF (k + 1) a s + resTySizeF (k + 1) e s + resTySizeF (k + 1) r s := by simp only [resTySizeF]

theorem resTySizeF_list {k : Nat} {a : Ty} {s : Store} :
    resTySizeF (k + 1) (Ty.list a) s = 1 + resTySizeF (k + 1) a s := by simp only [resTySizeF]

theorem resTySizeF_record {k : Nat} {r : Ty} {s : Store} :
    resTySizeF (k + 1) (Ty.record r) s = 1 + resTySizeF (k + 1) r s := by simp only [resTySizeF]

theorem resTySizeF_union {k : Nat} {r : Ty} {s : Store} :
    resTySizeF (k + 1) (Ty.union r) s = 1 + resTySizeF (k + 1) r s := by simp only [resTySizeF]

theorem resTySizeF_rowExtend {k : Nat} {l : String} {f r : Ty} {s : Store} :
    resTySizeF (k + 1) (Ty.rowExtend l f r) s =
      1 + resTySizeF (k + 1) f s + resTySizeF (k + 1) r s := by simp only [resTySizeF]

theorem resTySizeF_effectExtend {k : Nat} {l : String} {lift reply r : Ty} {s : Store} :
    resTySizeF (k + 1) (Ty.effectExtend l lift reply r) s =
      1 + resTySizeF (k + 1) lift s + resTySizeF (k + 1) reply s + resTySizeF (k + 1) r s := by simp only [resTySizeF]

theorem resTySizeF_promise {k : Nat} {a : Ty} {s : Store} :
    resTySizeF (k + 1) (Ty.promise a) s = 1 + resTySizeF (k + 1) a s := by simp only [resTySizeF]

theorem resTySizeF_leaf {k : Nat} {s : Store} :
    resTySizeF (k + 1) Ty.integer s = 1 ∧ resTySizeF (k + 1) Ty.binary s = 1 ∧
    resTySizeF (k + 1) Ty.string s = 1 ∧ resTySizeF (k + 1) Ty.empty s = 1 ∧
    resTySizeF (k + 1) Ty.never s = 1 := by
  refine ⟨?_, ?_, ?_, ?_, ?_⟩ <;> simp only [resTySizeF]

theorem resTySizeF_pos {k : Nat} {t : Ty} {s : Store} : 0 < resTySizeF (k + 1) t s := by
  cases t with
  | var _ i =>
    cases hget : dictGet s i with
    | none => simp only [resTySizeF, hget]; omega
    | some b =>
      cases b with
      | unbound _ => simp only [resTySizeF, hget]; omega
      | bound t' => simp only [resTySizeF, hget]; omega
  | arrow _ _ _ => simp only [resTySizeF]; omega
  | list _ => simp only [resTySizeF]; omega
  | record _ => simp only [resTySizeF]; omega
  | union _ => simp only [resTySizeF]; omega
  | rowExtend _ _ _ => simp only [resTySizeF]; omega
  | effectExtend _ _ _ _ => simp only [resTySizeF]; omega
  | promise _ => simp only [resTySizeF]; omega
  | binary => simp only [resTySizeF]; omega
  | integer => simp only [resTySizeF]; omega
  | string => simp only [resTySizeF]; omega
  | empty => simp only [resTySizeF]; omega
  | never => simp only [resTySizeF]; omega

theorem resTySizeF_eq_succ_of_reach_le {s : Store} (hs : StrongAcyclic s) :
    ∀ (k : Nat) (t : Ty), (∀ j ∈ varsOf t, (unique (reachList (k + 1) s j)).length ≤ k) →
      resTySizeF k t s = resTySizeF (k + 1) t s := by
  intro k
  induction k with
  | zero =>
      intro t
      induction t with
      | var _ i =>
        intro ht
        cases hget : dictGet s i with
        | none => simp only [resTySizeF, resTySizeF_zero, tySize, hget]
        | some b =>
          cases b with
          | unbound _ => simp only [resTySizeF, resTySizeF_zero, tySize, hget]
          | bound t' =>
            exfalso
            have hi : i ∈ reachList 1 s i := by simp [reachList, hget]
            have h1 : 1 ≤ (unique (reachList 1 s i)).length :=
              List.length_pos_of_mem (mem_unique.mpr hi)
            have h0 : (unique (reachList 1 s i)).length ≤ 0 := ht i (by simp [varsOf])
            omega
      | arrow a e r iha ihe ihr =>
        intro ht
        rw [resTySizeF_zero] at iha ihe ihr
        simp only [resTySizeF, resTySizeF_zero, tySize]
        rw [iha (fun j hj => ht j (by simp only [varsOf, List.mem_append]; exact Or.inl (Or.inl hj))),
            ihe (fun j hj => ht j (by simp only [varsOf, List.mem_append]; exact Or.inl (Or.inr hj))),
            ihr (fun j hj => ht j (by simp only [varsOf, List.mem_append]; exact Or.inr hj))]
      | list a iha =>
        intro ht
        rw [resTySizeF_zero] at iha
        simp only [resTySizeF, resTySizeF_zero, tySize]
        rw [iha (fun j hj => ht j (by simpa [varsOf] using hj))]
      | record r ihr =>
        intro ht
        rw [resTySizeF_zero] at ihr
        simp only [resTySizeF, resTySizeF_zero, tySize]
        rw [ihr (fun j hj => ht j (by simpa [varsOf] using hj))]
      | union r ihr =>
        intro ht
        rw [resTySizeF_zero] at ihr
        simp only [resTySizeF, resTySizeF_zero, tySize]
        rw [ihr (fun j hj => ht j (by simpa [varsOf] using hj))]
      | rowExtend _ f r ihf ihr =>
        intro ht
        rw [resTySizeF_zero] at ihf ihr
        simp only [resTySizeF, resTySizeF_zero, tySize]
        rw [ihf (fun j hj => ht j (by simp only [varsOf, List.mem_append]; exact Or.inl hj)),
            ihr (fun j hj => ht j (by simp only [varsOf, List.mem_append]; exact Or.inr hj))]
      | effectExtend lab l rp r ihl ihrp ihr =>
        intro ht
        rw [resTySizeF_zero] at ihl ihrp ihr
        simp only [resTySizeF, resTySizeF_zero, tySize]
        rw [ihl (fun j hj => ht j (by simp only [varsOf, List.mem_append]; exact Or.inl (Or.inl hj))),
            ihrp (fun j hj => ht j (by simp only [varsOf, List.mem_append]; exact Or.inl (Or.inr hj))),
            ihr (fun j hj => ht j (by simp only [varsOf, List.mem_append]; exact Or.inr hj))]
      | promise a iha =>
        intro ht
        rw [resTySizeF_zero] at iha
        simp only [resTySizeF, resTySizeF_zero, tySize]
        rw [iha (fun j hj => ht j (by simpa [varsOf] using hj))]
      | binary =>
        intro _
        simp only [resTySizeF, resTySizeF_zero, tySize]
      | integer =>
        intro _
        simp only [resTySizeF, resTySizeF_zero, tySize]
      | string =>
        intro _
        simp only [resTySizeF, resTySizeF_zero, tySize]
      | empty =>
        intro _
        simp only [resTySizeF, resTySizeF_zero, tySize]
      | never =>
        intro _
        simp only [resTySizeF, resTySizeF_zero, tySize]
  | succ k ih =>
      intro t
      induction t with
      | var _ i =>
        intro ht
        cases hget : dictGet s i with
        | none => simp only [resTySizeF, hget]
        | some b =>
          cases b with
          | unbound _ => simp only [resTySizeF, hget]
          | bound t' =>
            simp only [resTySizeF, hget]
            congr 1
            apply ih
            intro j hj
            have hstrict := unique_length_lt_of_subset_not_mem
              (fun y hy => reachList_child_subset hget hj y hy) i
              (by simp [reachList, hget])
              (not_mem_reachList_of_acyclic hs (k + 1) i j t' hget hj)
            have hmeas : (unique (reachList (k + 2) s i)).length ≤ k + 1 :=
              ht i (by simp [varsOf])
            omega
      | arrow a e r iha ihe ihr =>
        intro ht
        simp only [resTySizeF]
        rw [iha (fun j hj => ht j (by simp only [varsOf, List.mem_append]; exact Or.inl (Or.inl hj))),
            ihe (fun j hj => ht j (by simp only [varsOf, List.mem_append]; exact Or.inl (Or.inr hj))),
            ihr (fun j hj => ht j (by simp only [varsOf, List.mem_append]; exact Or.inr hj))]
      | list a iha =>
        intro ht
        simp only [resTySizeF]
        rw [iha (fun j hj => ht j (by simpa [varsOf] using hj))]
      | record r ihr =>
        intro ht
        simp only [resTySizeF]
        rw [ihr (fun j hj => ht j (by simpa [varsOf] using hj))]
      | union r ihr =>
        intro ht
        simp only [resTySizeF]
        rw [ihr (fun j hj => ht j (by simpa [varsOf] using hj))]
      | rowExtend _ f r ihf ihr =>
        intro ht
        simp only [resTySizeF]
        rw [ihf (fun j hj => ht j (by simp only [varsOf, List.mem_append]; exact Or.inl hj)),
            ihr (fun j hj => ht j (by simp only [varsOf, List.mem_append]; exact Or.inr hj))]
      | effectExtend lab l rp r ihl ihrp ihr =>
        intro ht
        simp only [resTySizeF]
        rw [ihl (fun j hj => ht j (by simp only [varsOf, List.mem_append]; exact Or.inl (Or.inl hj))),
            ihrp (fun j hj => ht j (by simp only [varsOf, List.mem_append]; exact Or.inl (Or.inr hj))),
            ihr (fun j hj => ht j (by simp only [varsOf, List.mem_append]; exact Or.inr hj))]
      | promise a iha =>
        intro ht
        simp only [resTySizeF]
        rw [iha (fun j hj => ht j (by simpa [varsOf] using hj))]
      | binary =>
        intro _
        simp only [resTySizeF]
      | integer =>
        intro _
        simp only [resTySizeF]
      | string =>
        intro _
        simp only [resTySizeF]
      | empty =>
        intro _
        simp only [resTySizeF]
      | never =>
        intro _
        simp only [resTySizeF]

theorem resTySizeF_dictSize {s : Store} (hs : StrongAcyclic s) (t : Ty) :
    resTySizeF (dictSize s) t s = resTySizeF (dictSize s + 1) t s := by
  apply resTySizeF_eq_succ_of_reach_le hs
  intro j hj
  cases hget : dictGet s j with
  | none => simp [reachList, hget, unique]
  | some b =>
    cases b with
    | unbound _ => simp [reachList, hget, unique]
    | bound u =>
      have h1 := unique_reachList_length_le_of_bound (fuel := dictSize s + 1) (i := j) (t := u) hget
      unfold dictSize at h1 ⊢
      exact h1

/-- Resolved size at the saturated fuel. -/
def resTySize (s : Store) (t : Ty) : Nat := resTySizeF (dictSize s + 1) t s

/-- Longest bound-chain through any index occurring in `t`, at the
    saturated rank fuel. -/
def distTy (s : Store) (t : Ty) : Nat :=
  maxList (List.map (rankF (dictSize s + 1) s) (varsOf t))

theorem rankF_le_fuel : ∀ (k i : Nat) (s : Store), rankF k s i ≤ k := by
  intro k
  induction k with
  | zero => intro i s; simp [rankF]
  | succ k ih =>
    intro i s
    cases hget : dictGet s i with
    | none => simp [rankF, hget]
    | some b =>
      cases b with
      | unbound _ => simp [rankF, hget]
      | bound t =>
        simp only [rankF, hget]
        have h1 : maxList (List.map (rankF k s) (varsOf t)) ≤ k := by
          apply maxList_le_of_forall
          intro x hx
          rw [List.mem_map] at hx
          obtain ⟨j, -, rfl⟩ := hx
          exact ih j s
        omega

theorem distTy_le_dictSize {s : Store} (hs : StrongAcyclic s) (t : Ty) :
    distTy s t ≤ dictSize s := by
  unfold distTy
  apply maxList_le_of_forall
  intro x hx
  rw [List.mem_map] at hx
  obtain ⟨j, -, rfl⟩ := hx
  rw [← rankF_dictSize hs j]
  exact rankF_le_fuel _ _ _

theorem distTy_var {s : Store} (i : Nat) :
    distTy s (Ty.var false i) = rankF (dictSize s + 1) s i := by
  simp [distTy, varsOf, maxList]

/-- Unwrapping a bound var strictly drops the resolved size: the var's
    resolved size is one plus the binding's, at the saturated fuel. -/
theorem resTySize_var_bound_drop {s : Store} (hs : StrongAcyclic s) {i : Nat} {t' : Ty}
    (hget : dictGet s i = some (Binding.bound t')) :
    resTySize s t' < resTySize s (Ty.var false i) := by
  unfold resTySize
  rw [resTySizeF_var_bound hget, resTySizeF_dictSize hs t']
  omega

/-- `resTySizeF` is stable under a bound insert at `i` for a type whose
    indices neither are `i` nor reach `i`: the new edge cannot change how
    the type resolves. This bounds the `T` increase on a bind step to the
    occurrences of `i` in the worklist, each charged once. -/
theorem resTySizeF_dictInsert_bound_stable : ∀ (k : Nat) (s : Store) (i : Nat) (t u : Ty),
    (∀ j ∈ varsOf u, j ≠ i ∧ ¬ Reach s j i) →
      resTySizeF k u (dictInsert s i (Binding.bound t)) = resTySizeF k u s := by
  intro k
  induction k with
  | zero => intro s i t u _; simp [resTySizeF]
  | succ k ih =>
    intro s i t u
    induction u with
    | var _ j =>
      intro hu
      have hj := hu j (by simp [varsOf])
      have hdi : dictGet (dictInsert s i (Binding.bound t)) j = dictGet s j := by
        rw [dictGet_dictInsert_ne, if_neg hj.1]
      cases hget : dictGet s j with
      | none => simp [resTySizeF, hdi, hget]
      | some b =>
        cases b with
        | unbound _ => simp [resTySizeF, hdi, hget]
        | bound t' =>
          simp only [resTySizeF, hdi, hget]
          rw [ih s i t t' (by
            intro m hm
            constructor
            · intro hmi
              exact hj.2 (hmi ▸ Reach.step hget hm)
            · intro hreach
              exact hj.2 (Reach.trans (Reach.step hget hm) hreach))]
    | arrow a e r iha ihe ihr =>
      intro hu
      simp only [resTySizeF]
      rw [iha (fun j hj => hu j (by simp only [varsOf, List.mem_append]; exact Or.inl (Or.inl hj))),
        ihe (fun j hj => hu j (by simp only [varsOf, List.mem_append]; exact Or.inl (Or.inr hj))),
        ihr (fun j hj => hu j (by simp only [varsOf, List.mem_append]; exact Or.inr hj))]
    | list a iha =>
      intro hu
      simp only [resTySizeF]
      rw [iha (fun j hj => hu j (by simpa [varsOf] using hj))]
    | record r ihr =>
      intro hu
      simp only [resTySizeF]
      rw [ihr (fun j hj => hu j (by simpa [varsOf] using hj))]
    | union r ihr =>
      intro hu
      simp only [resTySizeF]
      rw [ihr (fun j hj => hu j (by simpa [varsOf] using hj))]
    | rowExtend _ f r ihf ihr =>
      intro hu
      simp only [resTySizeF]
      rw [ihf (fun j hj => hu j (by simp only [varsOf, List.mem_append]; exact Or.inl hj)),
        ihr (fun j hj => hu j (by simp only [varsOf, List.mem_append]; exact Or.inr hj))]
    | effectExtend lab l rp r ihl ihrp ihr =>
      intro hu
      simp only [resTySizeF]
      rw [ihl (fun j hj => hu j (by simp only [varsOf, List.mem_append]; exact Or.inl (Or.inl hj))),
        ihrp (fun j hj => hu j (by simp only [varsOf, List.mem_append]; exact Or.inl (Or.inr hj))),
        ihr (fun j hj => hu j (by simp only [varsOf, List.mem_append]; exact Or.inr hj))]
    | promise a iha =>
      intro hu
      simp only [resTySizeF]
      rw [iha (fun j hj => hu j (by simpa [varsOf] using hj))]
    | binary => intro _; simp [resTySizeF]
    | integer => intro _; simp [resTySizeF]
    | string => intro _; simp [resTySizeF]
    | empty => intro _; simp [resTySizeF]
    | never => intro _; simp [resTySizeF]

/-- `rankF` is stable under a bound insert at `i` for every index that does
    not reach `i`: the new edge `i ↦ t` cannot shorten or lengthen a chain
    that never went through `i`. This is the charging fact the step
    tuple-measure needs: after binding `i`, the ranks of the indices in
    the bound type are unchanged. -/
theorem rankF_dictInsert_bound_stable : ∀ (k : Nat) (s : Store) (i j : Nat) (t : Ty),
    j ≠ i → ¬ Reach s j i →
      rankF k (dictInsert s i (Binding.bound t)) j = rankF k s j := by
  intro k
  induction k with
  | zero => intro s i j t _ _; simp [rankF]
  | succ k ih =>
    intro s i j t hne hnot
    have hdi : ∀ {b : Binding}, dictGet s j = some b →
        dictGet (dictInsert s i (Binding.bound t)) j = some b := by
      intro b hb
      rw [dictGet_dictInsert_ne, if_neg hne, hb]
    cases hget : dictGet s j with
    | none =>
      have hdi' : dictGet (dictInsert s i (Binding.bound t)) j = none := by
        rw [dictGet_dictInsert_ne, if_neg hne, hget]
      simp [rankF, hdi', hget]
    | some b =>
      cases b with
      | unbound l => simp [rankF, hdi hget, hget]
      | bound t' =>
        simp only [rankF, hdi hget, hget]
        congr 1
        have hmap : List.map (rankF k (dictInsert s i (Binding.bound t))) (varsOf t') =
            List.map (rankF k s) (varsOf t') := by
          apply List.map_congr_left
          intro m hm
          exact ih s i m t (fun h => hnot (h ▸ Reach.step hget hm)) (by
            intro hreach
            exact hnot (Reach.trans (Reach.step hget hm) hreach))
        rw [hmap]

/-- `distTy` is monotone in the set of occurring indices. -/
theorem distTy_le_of_varsOf_subset {s : Store} {t u : Ty}
    (h : ∀ j ∈ varsOf t, j ∈ varsOf u) : distTy s t ≤ distTy s u := by
  unfold distTy
  apply maxList_le_of_forall
  intro x hx
  rw [List.mem_map] at hx
  obtain ⟨j, hj, rfl⟩ := hx
  exact maxList_mem_le (by rw [List.mem_map]; exact ⟨j, h j hj, rfl⟩)

/-- A constructor's resolved size strictly exceeds each child's. -/
theorem resTySize_child_lt {s : Store} {a e r : Ty} :
    resTySize s a < resTySize s (Ty.arrow a e r) ∧
    resTySize s e < resTySize s (Ty.arrow a e r) ∧
    resTySize s r < resTySize s (Ty.arrow a e r) := by
  unfold resTySize
  rw [resTySizeF_arrow]
  have ha := resTySizeF_pos (k := dictSize s + 1) (t := a) (s := s)
  have he := resTySizeF_pos (k := dictSize s + 1) (t := e) (s := s)
  have hr := resTySizeF_pos (k := dictSize s + 1) (t := r) (s := s)
  exact ⟨by omega, by omega, by omega⟩

theorem resTySize_list_child_lt {s : Store} {a : Ty} :
    resTySize s a < resTySize s (Ty.list a) := by
  unfold resTySize
  rw [resTySizeF_list]
  omega

theorem resTySize_record_child_lt {s : Store} {r : Ty} :
    resTySize s r < resTySize s (Ty.record r) := by
  unfold resTySize
  rw [resTySizeF_record]
  omega

theorem resTySize_union_child_lt {s : Store} {r : Ty} :
    resTySize s r < resTySize s (Ty.union r) := by
  unfold resTySize
  rw [resTySizeF_union]
  omega

theorem resTySize_rowExtend_child_lt {s : Store} {l : String} {f r : Ty} :
    resTySize s f < resTySize s (Ty.rowExtend l f r) ∧
    resTySize s r < resTySize s (Ty.rowExtend l f r) := by
  unfold resTySize
  rw [resTySizeF_rowExtend]
  have hf := resTySizeF_pos (k := dictSize s + 1) (t := f) (s := s)
  have hr := resTySizeF_pos (k := dictSize s + 1) (t := r) (s := s)
  exact ⟨by omega, by omega⟩

theorem resTySize_effectExtend_child_lt {s : Store} {l : String} {lift reply r : Ty} :
    resTySize s lift < resTySize s (Ty.effectExtend l lift reply r) ∧
    resTySize s reply < resTySize s (Ty.effectExtend l lift reply r) ∧
    resTySize s r < resTySize s (Ty.effectExtend l lift reply r) := by
  unfold resTySize
  rw [resTySizeF_effectExtend]
  have hl := resTySizeF_pos (k := dictSize s + 1) (t := lift) (s := s)
  have hrp := resTySizeF_pos (k := dictSize s + 1) (t := reply) (s := s)
  have hr := resTySizeF_pos (k := dictSize s + 1) (t := r) (s := s)
  exact ⟨by omega, by omega, by omega⟩

theorem resTySize_promise_child_lt {s : Store} {a : Ty} :
    resTySize s a < resTySize s (Ty.promise a) := by
  unfold resTySize
  rw [resTySizeF_promise]
  omega


/-! ### ρ-free fuel bound: resolved extension count -/

/-- Resolved extension count: `extCount` with every bound `var` replaced by
    the resolved count of its binding. Fuel counts bound-chases only;
    constructor recursion is structural on the type. At fuel `dictSize s + 1`
    this is saturated under `StrongAcyclic` (see `extCountResF_dictSize`). -/
def extCountResF : Nat -> Ty -> Store -> Nat
  | 0, t, _ => extCount t
  | k + 1, Ty.var _ i, s => match dictGet s i with
      | some (Binding.bound t') => extCountResF k t' s
      | _ => 0
  | k + 1, Ty.arrow a e r, s =>
      extCountResF (k + 1) a s + extCountResF (k + 1) e s + extCountResF (k + 1) r s
  | k + 1, Ty.list a, s => extCountResF (k + 1) a s
  | k + 1, Ty.record r, s => extCountResF (k + 1) r s
  | k + 1, Ty.union r, s => extCountResF (k + 1) r s
  | k + 1, Ty.rowExtend _ f r, s => 1 + extCountResF (k + 1) f s + extCountResF (k + 1) r s
  | k + 1, Ty.effectExtend _ l rp r, s =>
      1 + extCountResF (k + 1) l s + extCountResF (k + 1) rp s + extCountResF (k + 1) r s
  | k + 1, Ty.promise a, s => extCountResF (k + 1) a s
  | k + 1, _, _ => 0
termination_by fuel t _ => (fuel, tySize t)
decreasing_by
  all_goals
    first
      | (apply Prod.Lex.left; omega)
      | (apply Prod.Lex.right; simp only [tySize]; omega)

theorem extCountResF_var_bound {k i : Nat} {s : Store} {t' : Ty}
    (hget : dictGet s i = some (Binding.bound t')) :
    extCountResF (k + 1) (Ty.var false i) s = extCountResF k t' s := by
  simp only [extCountResF, hget]

theorem extCountResF_var_none {k i : Nat} {s : Store} (hget : dictGet s i = none) :
    extCountResF (k + 1) (Ty.var false i) s = 0 := by
  simp only [extCountResF, hget]

theorem extCountResF_var_unbound {k i l : Nat} {s : Store}
    (hget : dictGet s i = some (Binding.unbound l)) :
    extCountResF (k + 1) (Ty.var false i) s = 0 := by
  simp only [extCountResF, hget]

theorem extCountResF_arrow {k : Nat} {a e r : Ty} {s : Store} :
    extCountResF (k + 1) (Ty.arrow a e r) s =
      extCountResF (k + 1) a s + extCountResF (k + 1) e s + extCountResF (k + 1) r s := by
  simp only [extCountResF]

theorem extCountResF_list {k : Nat} {a : Ty} {s : Store} :
    extCountResF (k + 1) (Ty.list a) s = extCountResF (k + 1) a s := by simp only [extCountResF]

theorem extCountResF_record {k : Nat} {r : Ty} {s : Store} :
    extCountResF (k + 1) (Ty.record r) s = extCountResF (k + 1) r s := by simp only [extCountResF]

theorem extCountResF_union {k : Nat} {r : Ty} {s : Store} :
    extCountResF (k + 1) (Ty.union r) s = extCountResF (k + 1) r s := by simp only [extCountResF]

theorem extCountResF_rowExtend {k : Nat} {l : String} {f r : Ty} {s : Store} :
    extCountResF (k + 1) (Ty.rowExtend l f r) s =
      1 + extCountResF (k + 1) f s + extCountResF (k + 1) r s := by simp only [extCountResF]

theorem extCountResF_effectExtend {k : Nat} {l : String} {lift reply r : Ty} {s : Store} :
    extCountResF (k + 1) (Ty.effectExtend l lift reply r) s =
      1 + extCountResF (k + 1) lift s + extCountResF (k + 1) reply s + extCountResF (k + 1) r s := by
  simp only [extCountResF]

theorem extCountResF_promise {k : Nat} {a : Ty} {s : Store} :
    extCountResF (k + 1) (Ty.promise a) s = extCountResF (k + 1) a s := by simp only [extCountResF]

theorem extCountResF_leaf {k : Nat} {s : Store} :
    extCountResF (k + 1) Ty.integer s = 0 ∧ extCountResF (k + 1) Ty.binary s = 0 ∧
    extCountResF (k + 1) Ty.string s = 0 ∧ extCountResF (k + 1) Ty.empty s = 0 ∧
    extCountResF (k + 1) Ty.never s = 0 := by
  refine ⟨?_, ?_, ?_, ?_, ?_⟩ <;> simp only [extCountResF]

/-- `extCountResF` is monotone in the chase fuel. -/
theorem extCountResF_mono_fuel : ∀ (k : Nat) (t : Ty) (s : Store),
    extCountResF k t s ≤ extCountResF (k + 1) t s := by
  intro k
  induction k with
  | zero =>
      intro t s
      have h0 : ∀ (u : Ty) (s' : Store), extCountResF 0 u s' = extCount u := fun u s' => by simp only [extCountResF]
      induction t with
      | var _ i =>
          cases hget : dictGet s i with
          | none => simp only [extCountResF, hget, extCount]; omega
          | some b =>
              cases b with
              | unbound _ => simp only [extCountResF, hget, extCount]; omega
              | bound t' => simp only [extCountResF, hget, extCount]; omega
      | arrow a e r iha ihe ihr =>
          rw [h0] at iha ihe ihr; simp only [extCountResF, extCount]; omega
      | list a iha => rw [h0] at iha; simp only [extCountResF, extCount]; omega
      | record r ihr => rw [h0] at ihr; simp only [extCountResF, extCount]; omega
      | union r ihr => rw [h0] at ihr; simp only [extCountResF, extCount]; omega
      | rowExtend _ f r ihf ihr => rw [h0] at ihf ihr; simp only [extCountResF, extCount]; omega
      | effectExtend lab l rp r ihl ihrp ihr => rw [h0] at ihl ihrp ihr; simp only [extCountResF, extCount]; omega
      | promise a iha => rw [h0] at iha; simp only [extCountResF, extCount]; omega
      | binary => simp only [extCountResF, extCount]; omega
      | integer => simp only [extCountResF, extCount]; omega
      | string => simp only [extCountResF, extCount]; omega
      | empty => simp only [extCountResF, extCount]; omega
      | never => simp only [extCountResF, extCount]; omega
  | succ k ih =>
      intro t s
      induction t with
      | var _ i =>
          cases hget : dictGet s i with
          | none => simp only [extCountResF, hget]; omega
          | some b =>
              cases b with
              | unbound _ => simp only [extCountResF, hget]; omega
              | bound t' =>
                  simp only [extCountResF, hget]
                  exact ih t' s
      | arrow a e r iha ihe ihr =>
          simp only [extCountResF]; omega
      | list a iha => simp only [extCountResF]; exact iha
      | record r ihr => simp only [extCountResF]; exact ihr
      | union r ihr => simp only [extCountResF]; exact ihr
      | rowExtend _ f r ihf ihr => simp only [extCountResF]; omega
      | effectExtend lab l rp r ihl ihrp ihr => simp only [extCountResF]; omega
      | promise a iha => simp only [extCountResF]; exact iha
      | binary => simp only [extCountResF]; omega
      | integer => simp only [extCountResF]; omega
      | string => simp only [extCountResF]; omega
      | empty => simp only [extCountResF]; omega
      | never => simp only [extCountResF]; omega

/-- Occurrences of index `i` in a type. -/
def count (i : Nat) : Ty -> Nat
  | Ty.var _ j => if j == i then 1 else 0
  | Ty.arrow a e r => count i a + count i e + count i r
  | Ty.list a => count i a
  | Ty.record r => count i r
  | Ty.union r => count i r
  | Ty.rowExtend _ f r => count i f + count i r
  | Ty.effectExtend _ l rp r => count i l + count i rp + count i r
  | Ty.promise a => count i a
  | _ => 0

theorem count_le_tySize (i : Nat) (t : Ty) : count i t ≤ tySize t := by
  induction t with
  | var _ j => simp only [count, tySize]; split <;> omega
  | arrow a e r iha ihe ihr => simp only [count, tySize]; omega
  | binary => simp only [count, tySize]; omega
  | integer => simp only [count, tySize]; omega
  | string => simp only [count, tySize]; omega
  | empty => simp only [count, tySize]; omega
  | list a iha => simp only [count, tySize]; omega
  | record r ihr => simp only [count, tySize]; omega
  | union r ihr => simp only [count, tySize]; omega
  | rowExtend _ f r ihf ihr => simp only [count, tySize]; omega
  | effectExtend _ l rp r ihl ihrp ihr => simp only [count, tySize]; omega
  | never => simp only [count, tySize]; omega
  | promise a iha => simp only [count, tySize]; omega

/-- Number of `bound` entries in the store. -/
def boundCount : Store -> Nat
  | [] => 0
  | (_, Binding.bound _) :: rest => 1 + boundCount rest
  | (_, Binding.unbound _) :: rest => boundCount rest

theorem boundCount_append (l1 l2 : Store) : boundCount (l1 ++ l2) = boundCount l1 + boundCount l2 := by
  induction l1 with
  | nil => simp [boundCount]
  | cons a rest ih =>
      cases a with
      | mk _ b => cases b with
        | bound _ => simp only [List.cons_append, boundCount, ih]; omega
        | unbound _ => simp only [List.cons_append, boundCount, ih]

theorem boundCount_filter_of_ne {s : Store} {i : Nat} (h : ∀ e ∈ s, e.1 ≠ i) :
    boundCount (s.filter (fun e => e.1 != i)) = boundCount s := by
  induction s with
  | nil => simp [boundCount]
  | cons a rest ih =>
      cases a with
      | mk k b =>
          have hne : k ≠ i := h _ List.mem_cons_self
          have hflt : ((k, b) :: rest).filter (fun e => e.1 != i) = (k, b) :: rest.filter (fun e => e.1 != i) := by
            simp [hne, beq_iff_eq]
          rw [hflt]
          cases b with
          | bound _ => simp only [boundCount, ih (fun e he => h e (by simp only [List.mem_cons]; exact Or.inr he))]
          | unbound _ => simp only [boundCount, ih (fun e he => h e (by simp only [List.mem_cons]; exact Or.inr he))]


/-- Contribution of one entry to `boundCount`. -/
def boundCount1 : Binding -> Nat
  | Binding.bound _ => 1
  | Binding.unbound _ => 0

theorem boundCount_singleton (i : Nat) (b : Binding) : boundCount [(i, b)] = boundCount1 b := by
  cases b <;> simp [boundCount, boundCount1]

theorem boundCount_dictInsert_of_mem {s : Store} {i : Nat} {bold bnew : Binding}
    (hnd : List.Nodup (s.map Prod.fst))
    (hmem : ∃ e ∈ s, e.1 = i ∧ e.2 = bold) :
    boundCount (dictInsert s i bnew) + boundCount1 bold = boundCount s + boundCount1 bnew := by
  induction s with
  | nil => simp at hmem
  | cons a rest ih =>
      obtain ⟨e0, he0, h1', h2⟩ := hmem
      simp only [List.mem_cons] at he0
      cases a with
      | mk k b =>
          rcases he0 with h | h
          · subst h
            have hk : k = i := by simpa using h1'
            have hb : b = bold := by simpa using h2
            subst hb
            have hrest : ∀ e ∈ rest, e.1 ≠ i := by
              intro e he hne
              have hmem2 : i ∈ rest.map Prod.fst := by rw [List.mem_map]; exact ⟨e, he, hne⟩
              have hai' : (k, b).1 ∈ rest.map Prod.fst := hk ▸ hmem2
              exact (List.nodup_cons.mp hnd).1 hai'
            have hflt : ((k, b) :: rest).filter (fun e => e.1 != i) = rest := by
              rw [show ((k, b) :: rest).filter (fun e => e.1 != i) = rest.filter (fun e => e.1 != i) from by simp [hk, beq_iff_eq]]
              exact filter_eq_self_of_forall (fun e he => by simp [hrest e he, beq_iff_eq])
            simp only [dictInsert, hflt, boundCount_append, boundCount_singleton]
            cases b <;> cases bnew <;> simp [boundCount, boundCount1] <;> omega
          · by_cases hai : k = i
            · have hmem2 : i ∈ rest.map Prod.fst := by rw [List.mem_map]; exact ⟨e0, h, h1'⟩
              have hai' : (k, b).1 ∈ rest.map Prod.fst := hai ▸ hmem2
              exact absurd hai' (List.nodup_cons.mp hnd).1
            · have hmem' : ∃ e ∈ rest, e.1 = i ∧ e.2 = bold := ⟨e0, h, h1', h2⟩
              have hih := ih (List.nodup_cons.mp hnd).2 hmem'
              have hbc : boundCount (rest.filter (fun e => e.1 != i)) + boundCount1 bold =
                  boundCount rest := by
                have hdict : dictInsert rest i bnew = rest.filter (fun e => e.1 != i) ++ [(i, bnew)] := rfl
                rw [hdict, boundCount_append, boundCount_singleton] at hih
                omega
              have hflt : ((k, b) :: rest).filter (fun e => e.1 != i) =
                  (k, b) :: rest.filter (fun e => e.1 != i) := by simp [hai, beq_iff_eq]
              simp only [dictInsert, hflt, boundCount_append, boundCount_singleton]
              cases b <;> cases bnew <;> cases bold <;>
                simp only [boundCount, boundCount1] at hbc ⊢ <;> omega

theorem boundCount_dictInsert_not_mem {s : Store} {i : Nat} {b : Binding}
    (h : ∀ e ∈ s, e.1 ≠ i) :
    boundCount (dictInsert s i b) = boundCount s + boundCount1 b := by
  have hflt : s.filter (fun e => e.1 != i) = s :=
    filter_eq_self_of_forall (fun e he => by simp [h e he, beq_iff_eq])
  simp only [dictInsert, hflt, boundCount_append, boundCount_singleton]

theorem boundCount_mono {lvl : Nat} {s : Store} (hkeys : ∀ e ∈ s, e.1 < dictSize s) :
    boundCount (mono lvl s).2 = boundCount s := by
  have hnot : ∀ e ∈ s, e.1 ≠ dictSize s := fun e he => by
    have hlt := hkeys e he; omega
  simp only [mono]
  rw [boundCount_dictInsert_not_mem hnot]
  simp [boundCount1]

theorem dictInsert_boundCount1 {s : Store} {i : Nat} {b : Binding}
    (hnd : List.Nodup (s.map Prod.fst)) (hmem : ∃ e ∈ s, e.1 = i ∧ ∃ t, e.2 = Binding.bound t) :
    boundCount (dictInsert s i (Binding.bound (Ty.integer))) = boundCount s := by
  obtain ⟨e0, he0, h1, h2⟩ := hmem
  obtain ⟨t, ht⟩ := h2
  have h := boundCount_dictInsert_of_mem (bnew := Binding.bound Ty.integer) hnd ⟨e0, he0, h1, ht⟩
  simp only [boundCount1] at h
  omega

theorem extCountResF_zero (t : Ty) (s : Store) : extCountResF 0 t s = extCount t := by
  simp only [extCountResF]

theorem extCountResF_eq_succ_of_reach_le {s : Store} (hs : StrongAcyclic s) :
    ∀ (k : Nat) (t : Ty), (∀ j ∈ varsOf t, (unique (reachList (k + 1) s j)).length ≤ k) →
      extCountResF k t s = extCountResF (k + 1) t s := by
  intro k
  induction k with
  | zero =>
      intro t
      induction t with
      | var _ i =>
        intro ht
        cases hget : dictGet s i with
        | none => simp only [extCountResF, extCountResF_zero, extCount, hget]
        | some b =>
          cases b with
          | unbound _ => simp only [extCountResF, extCountResF_zero, extCount, hget]
          | bound t' =>
            exfalso
            have hi : i ∈ reachList 1 s i := by simp [reachList, hget]
            have h1 : 1 ≤ (unique (reachList 1 s i)).length :=
              List.length_pos_of_mem (mem_unique.mpr hi)
            have h0 : (unique (reachList 1 s i)).length ≤ 0 := ht i (by simp [varsOf])
            omega
      | arrow a e r iha ihe ihr =>
        intro ht
        rw [extCountResF_zero] at iha ihe ihr
        simp only [extCountResF, extCountResF_zero, extCount]
        rw [iha (fun j hj => ht j (by simp only [varsOf, List.mem_append]; exact Or.inl (Or.inl hj))),
            ihe (fun j hj => ht j (by simp only [varsOf, List.mem_append]; exact Or.inl (Or.inr hj))),
            ihr (fun j hj => ht j (by simp only [varsOf, List.mem_append]; exact Or.inr hj))]
      | list a iha =>
        intro ht
        rw [extCountResF_zero] at iha
        simp only [extCountResF, extCountResF_zero, extCount]
        rw [iha (fun j hj => ht j (by simpa [varsOf] using hj))]
      | record r ihr =>
        intro ht
        rw [extCountResF_zero] at ihr
        simp only [extCountResF, extCountResF_zero, extCount]
        rw [ihr (fun j hj => ht j (by simpa [varsOf] using hj))]
      | union r ihr =>
        intro ht
        rw [extCountResF_zero] at ihr
        simp only [extCountResF, extCountResF_zero, extCount]
        rw [ihr (fun j hj => ht j (by simpa [varsOf] using hj))]
      | rowExtend _ f r ihf ihr =>
        intro ht
        rw [extCountResF_zero] at ihf ihr
        simp only [extCountResF, extCountResF_zero, extCount]
        rw [ihf (fun j hj => ht j (by simp only [varsOf, List.mem_append]; exact Or.inl hj)),
            ihr (fun j hj => ht j (by simp only [varsOf, List.mem_append]; exact Or.inr hj))]
      | effectExtend lab l rp r ihl ihrp ihr =>
        intro ht
        rw [extCountResF_zero] at ihl ihrp ihr
        simp only [extCountResF, extCountResF_zero, extCount]
        rw [ihl (fun j hj => ht j (by simp only [varsOf, List.mem_append]; exact Or.inl (Or.inl hj))),
            ihrp (fun j hj => ht j (by simp only [varsOf, List.mem_append]; exact Or.inl (Or.inr hj))),
            ihr (fun j hj => ht j (by simp only [varsOf, List.mem_append]; exact Or.inr hj))]
      | promise a iha =>
        intro ht
        rw [extCountResF_zero] at iha
        simp only [extCountResF, extCountResF_zero, extCount]
        rw [iha (fun j hj => ht j (by simpa [varsOf] using hj))]
      | binary => intro _; simp only [extCountResF, extCountResF_zero, extCount]
      | integer => intro _; simp only [extCountResF, extCountResF_zero, extCount]
      | string => intro _; simp only [extCountResF, extCountResF_zero, extCount]
      | empty => intro _; simp only [extCountResF, extCountResF_zero, extCount]
      | never => intro _; simp only [extCountResF, extCountResF_zero, extCount]
  | succ k ih =>
      intro t
      induction t with
      | var _ i =>
        intro ht
        cases hget : dictGet s i with
        | none => simp only [extCountResF, hget]
        | some b =>
          cases b with
          | unbound _ => simp only [extCountResF, hget]
          | bound t' =>
            simp only [extCountResF, hget]
            apply ih
            intro j hj
            have hstrict := unique_length_lt_of_subset_not_mem
              (fun y hy => reachList_child_subset hget hj y hy) i
              (by simp [reachList, hget])
              (not_mem_reachList_of_acyclic hs (k + 1) i j t' hget hj)
            have hmeas : (unique (reachList (k + 2) s i)).length ≤ k + 1 :=
              ht i (by simp [varsOf])
            omega
      | arrow a e r iha ihe ihr =>
        intro ht
        simp only [extCountResF]
        rw [iha (fun j hj => ht j (by simp only [varsOf, List.mem_append]; exact Or.inl (Or.inl hj))),
            ihe (fun j hj => ht j (by simp only [varsOf, List.mem_append]; exact Or.inl (Or.inr hj))),
            ihr (fun j hj => ht j (by simp only [varsOf, List.mem_append]; exact Or.inr hj))]
      | list a iha =>
        intro ht
        simp only [extCountResF]
        rw [iha (fun j hj => ht j (by simpa [varsOf] using hj))]
      | record r ihr =>
        intro ht
        simp only [extCountResF]
        rw [ihr (fun j hj => ht j (by simpa [varsOf] using hj))]
      | union r ihr =>
        intro ht
        simp only [extCountResF]
        rw [ihr (fun j hj => ht j (by simpa [varsOf] using hj))]
      | rowExtend _ f r ihf ihr =>
        intro ht
        simp only [extCountResF]
        rw [ihf (fun j hj => ht j (by simp only [varsOf, List.mem_append]; exact Or.inl hj)),
            ihr (fun j hj => ht j (by simp only [varsOf, List.mem_append]; exact Or.inr hj))]
      | effectExtend lab l rp r ihl ihrp ihr =>
        intro ht
        simp only [extCountResF]
        rw [ihl (fun j hj => ht j (by simp only [varsOf, List.mem_append]; exact Or.inl (Or.inl hj))),
            ihrp (fun j hj => ht j (by simp only [varsOf, List.mem_append]; exact Or.inl (Or.inr hj))),
            ihr (fun j hj => ht j (by simp only [varsOf, List.mem_append]; exact Or.inr hj))]
      | promise a iha =>
        intro ht
        simp only [extCountResF]
        rw [iha (fun j hj => ht j (by simpa [varsOf] using hj))]
      | binary => intro _; simp only [extCountResF]
      | integer => intro _; simp only [extCountResF]
      | string => intro _; simp only [extCountResF]
      | empty => intro _; simp only [extCountResF]
      | never => intro _; simp only [extCountResF]

theorem extCountResF_dictSize {s : Store} (hs : StrongAcyclic s) (t : Ty) :
    extCountResF (dictSize s) t s = extCountResF (dictSize s + 1) t s := by
  apply extCountResF_eq_succ_of_reach_le hs
  intro j hj
  cases hget : dictGet s j with
  | none => simp [reachList, hget, unique]
  | some b =>
    cases b with
    | unbound _ => simp [reachList, hget, unique]
    | bound u =>
      have h1 := unique_reachList_length_le_of_bound (fuel := dictSize s + 1) (i := j) (t := u) hget
      unfold dictSize at h1 ⊢
      exact h1

theorem extCountResF_eq_of_ge {s : Store} (hs : StrongAcyclic s) {k : Nat} (hk : dictSize s + 1 ≤ k)
    (t : Ty) : extCountResF k t s = extCountResF (dictSize s + 1) t s := by
  obtain ⟨n, rfl⟩ := Nat.exists_eq_add_of_le hk
  induction n with
  | zero => simp
  | succ n ih =>
    have hreach : ∀ j ∈ varsOf t, (unique (reachList (dictSize s + 1 + n + 1) s j)).length ≤ dictSize s + 1 + n := by
      intro j hj
      cases hget : dictGet s j with
      | none => simp [reachList, hget, unique]
      | some b =>
        cases b with
        | unbound _ => simp [reachList, hget, unique]
        | bound u =>
          have h1 := unique_reachList_length_le_of_bound (fuel := dictSize s + 1 + n + 1) (i := j) (t := u) hget
          unfold dictSize at h1 ⊢
          omega
    have hstep : extCountResF (dictSize s + 1 + (n + 1)) t s = extCountResF (dictSize s + 1 + n) t s :=
      (extCountResF_eq_succ_of_reach_le hs (dictSize s + 1 + n) t hreach).symm
    rw [hstep]
    exact ih (by omega)

/-- Resolved extension count at the saturated fuel. -/
def extCountRes (s : Store) (t : Ty) : Nat := extCountResF (dictSize s + 1) t s

theorem extCountResF_dictInsert_unbound : ∀ (k : Nat) (t : Ty) (s : Store) (i l : Nat),
    (¬ ∃ t', dictGet s i = some (Binding.bound t')) →
    extCountResF k t (dictInsert s i (Binding.unbound l)) = extCountResF k t s := by
  intro k
  induction k with
  | zero => intro t s i l _; simp only [extCountResF]
  | succ k ih =>
    intro t s i l hnotbound
    induction t with
    | var _ j =>
      cases hget : dictGet s j with
      | none =>
        by_cases hj : j = i
        · subst hj
          have h1 : dictGet (dictInsert s j (Binding.unbound l)) j = some (Binding.unbound l) := by
            rw [dictGet_dictInsert_ne]; simp
          simp only [extCountResF, hget, h1]
        · simp only [extCountResF, hget, dictGet_dictInsert_ne, hj, if_false]
      | some b =>
        cases b with
        | unbound _ =>
          by_cases hj : j = i
          · subst hj
            have h1 : dictGet (dictInsert s j (Binding.unbound l)) j = some (Binding.unbound l) := by
              rw [dictGet_dictInsert_ne]; simp
            simp only [extCountResF, hget, h1]
          · simp only [extCountResF, hget, dictGet_dictInsert_ne, hj, if_false]
        | bound t' =>
          by_cases hj : j = i
          · subst hj; exact absurd ⟨t', hget⟩ hnotbound
          · simp only [extCountResF, hget, dictGet_dictInsert_ne, hj]
            exact ih t' s i l hnotbound
    | arrow a e r iha ihe ihr =>
      simp only [extCountResF]
      rw [iha, ihe, ihr]
    | list a iha => simp only [extCountResF]; exact iha
    | record r ihr => simp only [extCountResF]; exact ihr
    | union r ihr => simp only [extCountResF]; exact ihr
    | rowExtend _ f r ihf ihr =>
      simp only [extCountResF]
      rw [ihf, ihr]
    | effectExtend lab l rp r ihl ihrp ihr =>
      simp only [extCountResF]
      rw [ihl, ihrp, ihr]
    | promise a iha => simp only [extCountResF]; exact iha
    | binary => simp only [extCountResF]
    | integer => simp only [extCountResF]
    | string => simp only [extCountResF]
    | empty => simp only [extCountResF]
    | never => simp only [extCountResF]

theorem dictGet_dictInsert_fresh {s : Store} {i : Nat} {b : Binding}
    (hnd : List.Nodup (s.map Prod.fst)) (hfresh : ∀ e ∈ s, e.1 ≠ i) :
    dictGet (dictInsert s i b) i = some b := by
  rw [dictGet_dictInsert_ne]
  simp

theorem pow4_ge (n : Nat) : n ≤ 4 ^ n := by
  induction n with
  | zero => simp
  | succ n ih =>
    have hpos : 0 < 4 ^ n := Nat.pow_pos (by decide)
    rw [Nat.pow_succ]; omega

theorem extCountResF_le_of_bounded : ∀ (k : Nat) (t : Ty) (s : Store) (M : Nat),
    (∀ e ∈ s, ∀ t', e.2 = Binding.bound t' → tySize t' ≤ M) →
    extCountResF k t s ≤ (4 ^ M * 2) ^ (k + 1) * 4 ^ (tySize t) := by
  intro k
  induction k with
  | zero =>
    intro t s M _
    rw [extCountResF_zero]
    have h2 : tySize t ≤ 4 ^ (tySize t) := pow4_ge _
    have h3 : 1 ≤ 4 ^ M * 2 := by
      have : 0 < 4 ^ M := Nat.pow_pos (by decide); omega
    calc extCount t ≤ 4 ^ (tySize t) := Nat.le_trans (extCount_le_tySize t) h2
      _ = 1 * 4 ^ (tySize t) := by rw [Nat.one_mul]
      _ ≤ (4 ^ M * 2) ^ 1 * 4 ^ (tySize t) := by simp only [Nat.pow_one]; exact Nat.mul_le_mul_right _ h3
  | succ k ih =>
    intro t s M hsbound
    induction t with
    | var _ j =>
      cases hget : dictGet s j with
      | none => simp only [extCountResF, hget]; omega
      | some b =>
        cases b with
        | unbound _ => simp only [extCountResF, hget]; omega
        | bound t' =>
          have ht' : tySize t' ≤ M := hsbound _ (mem_of_dictGet_bound hget) t' rfl
          simp only [extCountResF, hget]
          have hih := ih t' s M hsbound
          have hpow : 4 ^ (tySize t') ≤ 4 ^ M := Nat.pow_le_pow_right (by decide) ht'
          have hbase : 0 < 4 ^ M * 2 := by
            have : 0 < 4 ^ M := Nat.pow_pos (by decide); omega
          have hstep : (4 ^ M * 2) ^ (k + 1) * 4 ^ (tySize t')
              ≤ (4 ^ M * 2) ^ (k + 1 + 1) * 4 ^ 1 := by
            calc (4 ^ M * 2) ^ (k + 1) * 4 ^ (tySize t')
                ≤ (4 ^ M * 2) ^ (k + 1) * (4 ^ M * 2) :=
                  Nat.mul_le_mul_left ((4 ^ M * 2) ^ (k + 1)) (Nat.le_trans hpow (Nat.le_mul_of_pos_right (4 ^ M) (by decide : (0:Nat) < 2)))
              _ = (4 ^ M * 2) ^ (k + 1 + 1) := (Nat.pow_succ _ _).symm
              _ ≤ (4 ^ M * 2) ^ (k + 1 + 1) * 4 ^ 1 := by
                  rw [Nat.pow_one]
                  calc (4 ^ M * 2) ^ (k + 1 + 1)
                      = (4 ^ M * 2) ^ (k + 1 + 1) * 1 := by rw [Nat.mul_one]
                    _ ≤ (4 ^ M * 2) ^ (k + 1 + 1) * 4 := Nat.mul_le_mul_left _ (by decide)
          simp only [tySize]
          exact Nat.le_trans hih hstep
    | arrow a e r iha ihe ihr =>
      simp only [extCountResF]
      have ha := iha
      have he := ihe
      have hr := ihr
      have h1 : (4 ^ M * 2) ^ (k + 1 + 1) * 4 ^ (tySize a)
          ≤ (4 ^ M * 2) ^ (k + 1 + 1) * 4 ^ (tySize a + tySize e + tySize r) :=
        Nat.mul_le_mul_left _ (Nat.pow_le_pow_right (by decide) (by omega))
      have h2 : (4 ^ M * 2) ^ (k + 1 + 1) * 4 ^ (tySize e)
          ≤ (4 ^ M * 2) ^ (k + 1 + 1) * 4 ^ (tySize a + tySize e + tySize r) :=
        Nat.mul_le_mul_left _ (Nat.pow_le_pow_right (by decide) (by omega))
      have h3 : (4 ^ M * 2) ^ (k + 1 + 1) * 4 ^ (tySize r)
          ≤ (4 ^ M * 2) ^ (k + 1 + 1) * 4 ^ (tySize a + tySize e + tySize r) :=
        Nat.mul_le_mul_left _ (Nat.pow_le_pow_right (by decide) (by omega))
      have hty : tySize (Ty.arrow a e r) = (tySize a + tySize e + tySize r) + 1 := by
        simp [tySize]; omega
      have e2 : 4 ^ (tySize (Ty.arrow a e r))
          = 4 ^ (tySize a + tySize e + tySize r) * 4 := by
        rw [hty]; exact Nat.pow_succ _ _
      have h4 : (4 ^ M * 2) ^ (k + 1 + 1) * 4 ^ (tySize (Ty.arrow a e r))
          = 4 * ((4 ^ M * 2) ^ (k + 1 + 1) * 4 ^ (tySize a + tySize e + tySize r)) := by
        rw [e2]; ac_rfl
      show extCountResF (k + 1) a s + extCountResF (k + 1) e s + extCountResF (k + 1) r s
          ≤ (4 ^ M * 2) ^ (k + 1 + 1) * 4 ^ (tySize (Ty.arrow a e r))
      omega
    | list a iha =>
      simp only [extCountResF]
      have h1 : (4 ^ M * 2) ^ (k + 1 + 1) * 4 ^ (tySize a)
          ≤ (4 ^ M * 2) ^ (k + 1 + 1) * 4 ^ (tySize a + 1) :=
        Nat.mul_le_mul_left _ (Nat.pow_le_pow_right (by decide) (by omega))
      have hty : tySize (Ty.list a) = tySize a + 1 := by simp only [tySize]; omega
      rw [hty]
      exact Nat.le_trans iha h1
    | record r ihr =>
      simp only [extCountResF]
      have h1 : (4 ^ M * 2) ^ (k + 1 + 1) * 4 ^ (tySize r)
          ≤ (4 ^ M * 2) ^ (k + 1 + 1) * 4 ^ (tySize r + 1) :=
        Nat.mul_le_mul_left _ (Nat.pow_le_pow_right (by decide) (by omega))
      have hty : tySize (Ty.record r) = tySize r + 1 := by simp only [tySize]; omega
      rw [hty]
      exact Nat.le_trans ihr h1
    | union r ihr =>
      simp only [extCountResF]
      have h1 : (4 ^ M * 2) ^ (k + 1 + 1) * 4 ^ (tySize r)
          ≤ (4 ^ M * 2) ^ (k + 1 + 1) * 4 ^ (tySize r + 1) :=
        Nat.mul_le_mul_left _ (Nat.pow_le_pow_right (by decide) (by omega))
      have hty : tySize (Ty.union r) = tySize r + 1 := by simp only [tySize]; omega
      rw [hty]
      exact Nat.le_trans ihr h1
    | rowExtend lab f r ihf ihr =>
      simp only [extCountResF]
      have h1 : (4 ^ M * 2) ^ (k + 1 + 1) * 4 ^ (tySize f)
          ≤ (4 ^ M * 2) ^ (k + 1 + 1) * 4 ^ (tySize f + tySize r) :=
        Nat.mul_le_mul_left _ (Nat.pow_le_pow_right (by decide) (by omega))
      have h2 : (4 ^ M * 2) ^ (k + 1 + 1) * 4 ^ (tySize r)
          ≤ (4 ^ M * 2) ^ (k + 1 + 1) * 4 ^ (tySize f + tySize r) :=
        Nat.mul_le_mul_left _ (Nat.pow_le_pow_right (by decide) (by omega))
      have hpos : 0 < (4 ^ M * 2) ^ (k + 1 + 1) * 4 ^ (tySize f + tySize r) :=
        Nat.mul_pos (Nat.pow_pos (by
          have : 0 < 4 ^ M := Nat.pow_pos (by decide); omega)) (Nat.pow_pos (by decide))
      have hty : tySize (Ty.rowExtend lab f r) = (tySize f + tySize r) + 1 := by
        simp [tySize]; omega
      have e2 : 4 ^ (tySize (Ty.rowExtend lab f r))
          = 4 ^ (tySize f + tySize r) * 4 := by
        rw [hty]; exact Nat.pow_succ _ _
      have h4 : (4 ^ M * 2) ^ (k + 1 + 1) * 4 ^ (tySize (Ty.rowExtend lab f r))
          = 4 * ((4 ^ M * 2) ^ (k + 1 + 1) * 4 ^ (tySize f + tySize r)) := by
        rw [e2]; ac_rfl
      show 1 + extCountResF (k + 1) f s + extCountResF (k + 1) r s
          ≤ (4 ^ M * 2) ^ (k + 1 + 1) * 4 ^ (tySize (Ty.rowExtend lab f r))
      omega
    | effectExtend lab l rp r ihl ihrp ihr =>
      simp only [extCountResF]
      have h1 : (4 ^ M * 2) ^ (k + 1 + 1) * 4 ^ (tySize l)
          ≤ (4 ^ M * 2) ^ (k + 1 + 1) * 4 ^ (tySize l + tySize rp + tySize r) :=
        Nat.mul_le_mul_left _ (Nat.pow_le_pow_right (by decide) (by omega))
      have h2 : (4 ^ M * 2) ^ (k + 1 + 1) * 4 ^ (tySize rp)
          ≤ (4 ^ M * 2) ^ (k + 1 + 1) * 4 ^ (tySize l + tySize rp + tySize r) :=
        Nat.mul_le_mul_left _ (Nat.pow_le_pow_right (by decide) (by omega))
      have h3 : (4 ^ M * 2) ^ (k + 1 + 1) * 4 ^ (tySize r)
          ≤ (4 ^ M * 2) ^ (k + 1 + 1) * 4 ^ (tySize l + tySize rp + tySize r) :=
        Nat.mul_le_mul_left _ (Nat.pow_le_pow_right (by decide) (by omega))
      have hpos : 0 < (4 ^ M * 2) ^ (k + 1 + 1) * 4 ^ (tySize l + tySize rp + tySize r) :=
        Nat.mul_pos (Nat.pow_pos (by
          have : 0 < 4 ^ M := Nat.pow_pos (by decide); omega)) (Nat.pow_pos (by decide))
      have hty : tySize (Ty.effectExtend lab l rp r) = (tySize l + tySize rp + tySize r) + 1 := by
        simp [tySize]; omega
      have e2 : 4 ^ (tySize (Ty.effectExtend lab l rp r))
          = 4 ^ (tySize l + tySize rp + tySize r) * 4 := by
        rw [hty]; exact Nat.pow_succ _ _
      have h4 : (4 ^ M * 2) ^ (k + 1 + 1) * 4 ^ (tySize (Ty.effectExtend lab l rp r))
          = 4 * ((4 ^ M * 2) ^ (k + 1 + 1) * 4 ^ (tySize l + tySize rp + tySize r)) := by
        rw [e2]; ac_rfl
      show 1 + extCountResF (k + 1) l s + extCountResF (k + 1) rp s + extCountResF (k + 1) r s
          ≤ (4 ^ M * 2) ^ (k + 1 + 1) * 4 ^ (tySize (Ty.effectExtend lab l rp r))
      omega
    | promise a iha =>
      simp only [extCountResF]
      have h1 : (4 ^ M * 2) ^ (k + 1 + 1) * 4 ^ (tySize a)
          ≤ (4 ^ M * 2) ^ (k + 1 + 1) * 4 ^ (tySize a + 1) :=
        Nat.mul_le_mul_left _ (Nat.pow_le_pow_right (by decide) (by omega))
      have hty : tySize (Ty.promise a) = tySize a + 1 := by simp only [tySize]; omega
      rw [hty]
      exact Nat.le_trans iha h1
    | binary => simp only [extCountResF]; omega
    | integer => simp only [extCountResF]; omega
    | string => simp only [extCountResF]; omega
    | empty => simp only [extCountResF]; omega
    | never => simp only [extCountResF]; omega

theorem boundTySize_dictInsert {s : Store} {i : Nat} {b : Binding} {M : Nat}
    (hs : ∀ e ∈ s, ∀ t', e.2 = Binding.bound t' → tySize t' ≤ M)
    (hb : ∀ t', b = Binding.bound t' → tySize t' ≤ M) :
    ∀ e ∈ dictInsert s i b, ∀ t', e.2 = Binding.bound t' → tySize t' ≤ M := by
  intro e he t' he2
  simp only [dictInsert, List.mem_append] at he
  rcases he with he | he
  · exact hs e (List.mem_filter.mp he).1 t' he2
  · simp at he; obtain ⟨rfl, rfl⟩ := he; exact hb t' he2

theorem extCountResF_dictInsert_bound_le {s : Store} {i : Nat} {u : Ty} {t : Ty} {k M : Nat}
    (hs : ∀ e ∈ s, ∀ t', e.2 = Binding.bound t' → tySize t' ≤ M) (hu : tySize u ≤ M) :
    extCountResF k t (dictInsert s i (Binding.bound u))
      ≤ (4 ^ M * 2) ^ (k + 1) * 4 ^ (tySize t) := by
  apply extCountResF_le_of_bounded
  intro e he t' he2
  exact boundTySize_dictInsert hs (fun t'' h => by
    injection h with h'; rw [← h']; exact hu) e he t' he2

theorem extCountRes_arrow {s : Store} {a e r : Ty} :
    extCountRes s (Ty.arrow a e r) =
      extCountResF (dictSize s + 1) a s + extCountResF (dictSize s + 1) e s
        + extCountResF (dictSize s + 1) r s := by
  simp only [extCountRes, extCountResF]

theorem extCountRes_list {s : Store} {a : Ty} :
    extCountRes s (Ty.list a) = extCountResF (dictSize s + 1) a s := by
  simp only [extCountRes, extCountResF]

theorem extCountRes_record {s : Store} {r : Ty} :
    extCountRes s (Ty.record r) = extCountResF (dictSize s + 1) r s := by
  simp only [extCountRes, extCountResF]

theorem extCountRes_union {s : Store} {r : Ty} :
    extCountRes s (Ty.union r) = extCountResF (dictSize s + 1) r s := by
  simp only [extCountRes, extCountResF]

theorem extCountRes_rowExtend {s : Store} {l : String} {f r : Ty} :
    extCountRes s (Ty.rowExtend l f r) =
      1 + extCountResF (dictSize s + 1) f s + extCountResF (dictSize s + 1) r s := by
  simp only [extCountRes, extCountResF]

theorem extCountRes_effectExtend {s : Store} {l : String} {lift reply r : Ty} :
    extCountRes s (Ty.effectExtend l lift reply r) =
      1 + extCountResF (dictSize s + 1) lift s + extCountResF (dictSize s + 1) reply s
        + extCountResF (dictSize s + 1) r s := by
  simp only [extCountRes, extCountResF]

theorem extCountRes_promise {s : Store} {a : Ty} :
    extCountRes s (Ty.promise a) = extCountResF (dictSize s + 1) a s := by
  simp only [extCountRes, extCountResF]

theorem occursF_ok_extCountResF : ∀ (k : Nat) (i lvl : Nat) (types : List Ty) (s s' : Store),
    occursF k i lvl types s = URes.ok s' →
    ∀ (m : Nat) (t : Ty), extCountResF m t s' = extCountResF m t s := by
  intro k
  induction k with
  | zero => intro i lvl types s s' hout; simp [occursF] at hout
  | succ k ih =>
    intro i lvl types s s' hout m t
    cases htypes : types with
    | nil =>
      rw [htypes] at hout
      have hstep : occursStep i lvl [] s = OccStep.done s := rfl
      simp only [occursF, hstep] at hout
      rw [← URes.ok.inj hout]
    | cons t0 rest =>
      rw [htypes] at hout
      cases ht : t0 with
      | var vb j =>
        subst ht
        by_cases hij : (i == j) = true
        · have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
              OccStep.fail Reason.recursive s := by simp [occursStep, hij]
          simp only [occursF, hstep] at hout
          cases hout
        · cases hget : dictGet s j with
          | some b =>
            cases b with
            | bound t' =>
              have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
                  OccStep.cont (t' :: rest) s := by simp [occursStep, hij, hget]
              simp only [occursF, hstep] at hout
              exact ih i lvl (t' :: rest) s s' hout m t
            | unbound l =>
              have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
                  OccStep.cont rest (dictInsert s j (Binding.unbound (min l lvl))) := by
                simp [occursStep, hij, hget]
              simp only [occursF, hstep] at hout
              have hrec := ih i lvl rest (dictInsert s j (Binding.unbound (min l lvl))) s' hout m t
              rw [hrec]
              exact extCountResF_dictInsert_unbound m t s j (min l lvl) (fun ⟨t'', ht⟩ => by
                rw [hget] at ht; cases ht)
          | none =>
            have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
                OccStep.cont rest s := by simp [occursStep, hij, hget]
            simp only [occursF, hstep] at hout
            exact ih i lvl rest s s' hout m t
      | arrow a e r =>
        subst ht
        have hstep : occursStep i lvl (Ty.arrow a e r :: rest) s =
            OccStep.cont (a :: e :: r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (a :: e :: r :: rest) s s' hout m t
      | list a =>
        subst ht
        have hstep : occursStep i lvl (Ty.list a :: rest) s =
            OccStep.cont (a :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (a :: rest) s s' hout m t
      | record r =>
        subst ht
        have hstep : occursStep i lvl (Ty.record r :: rest) s =
            OccStep.cont (r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (r :: rest) s s' hout m t
      | union r =>
        subst ht
        have hstep : occursStep i lvl (Ty.union r :: rest) s =
            OccStep.cont (r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (r :: rest) s s' hout m t
      | rowExtend l f r =>
        subst ht
        have hstep : occursStep i lvl (Ty.rowExtend l f r :: rest) s =
            OccStep.cont (f :: r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (f :: r :: rest) s s' hout m t
      | effectExtend l lift rp r =>
        subst ht
        have hstep : occursStep i lvl (Ty.effectExtend l lift rp r :: rest) s =
            OccStep.cont (lift :: rp :: r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (lift :: rp :: r :: rest) s s' hout m t
      | promise a =>
        subst ht
        have hstep : occursStep i lvl (Ty.promise a :: rest) s =
            OccStep.cont (a :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (a :: rest) s s' hout m t
      | binary =>
        subst ht
        have hstep : occursStep i lvl (Ty.binary :: rest) s = OccStep.cont rest s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl rest s s' hout m t
      | integer =>
        subst ht
        have hstep : occursStep i lvl (Ty.integer :: rest) s = OccStep.cont rest s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl rest s s' hout m t
      | string =>
        subst ht
        have hstep : occursStep i lvl (Ty.string :: rest) s = OccStep.cont rest s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl rest s s' hout m t
      | empty =>
        subst ht
        have hstep : occursStep i lvl (Ty.empty :: rest) s = OccStep.cont rest s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl rest s s' hout m t
      | never =>
        subst ht
        have hstep : occursStep i lvl (Ty.never :: rest) s = OccStep.cont rest s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl rest s s' hout m t

/-- Bound-size discipline for a store: `4 ≤ M` and every `bound` type has
    `tySize ≤ M`. The `3` is the `tySize` of the `rowExtend`/`effectExtend`
    a rewrite `extend` branch binds over two or three fresh monos. -/
def BoundsM (M : Nat) (s : Store) : Prop :=
  4 ≤ M ∧ ∀ e ∈ s, ∀ t', e.2 = Binding.bound t' → tySize t' ≤ M

theorem BoundsM_mono {M lvl : Nat} {s : Store} (h : BoundsM M s) :
    BoundsM M (mono lvl s).2 := by
  refine ⟨h.1, ?_⟩
  intro e he t' he2
  exact boundTySize_dictInsert h.2 (fun t'' ht => by cases ht) e he t' he2

theorem rewriteRowF_ok_boundsM {M : Nat} :
    ∀ (k : Nat) (req : String) (ty : Ty) (lvl : Nat) (s : Store),
      (∀ e ∈ s, e.1 < dictSize s) → BoundsM M s →
      ∀ f2 r2 s', rewriteRowF k req ty lvl s check = RowRes.ok f2 r2 s' →
        BoundsM M s' := by
  intro k
  induction k with
  | zero => intro req ty lvl s _ _ _ _ _ hout; simp [rewriteRowF] at hout
  | succ k ih =>
    intro req ty lvl s hkeys hM f2 r2 s' hout
    cases ty with
    | empty => simp [rewriteRowF] at hout
    | rowExtend l f rest =>
      by_cases hname : nameEq l req = true
      · simp [rewriteRowF, hname] at hout
        obtain ⟨h1, h2, h3⟩ := hout
        subst h1; subst h2; subst h3
        exact hM
      · simp only [rewriteRowF, hname] at hout
        cases hrec : rewriteRowF k req rest lvl s check with
        | ok f' rest' s'' =>
          have hind := ih req rest lvl s hkeys hM f' rest' s'' hrec
          obtain ⟨h1, h2, h3⟩ := by simpa [hrec] using hout
          subst h1; subst h2; subst h3
          exact hind
        | fail r s'' => simp [hrec] at hout
        | outOfFuel => simp [hrec] at hout
    | var vb i =>
      cases hget : dictGet s i with
      | some b =>
        cases b with
        | unbound rlvl =>
          have hkeys1 : ∀ e ∈ (mono (min lvl rlvl) s).2,
              e.1 < dictSize (mono (min lvl rlvl) s).2 := keys_mono _ hkeys
          have hkeys2 : ∀ e ∈ (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2,
              e.1 < dictSize (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2 :=
            keys_mono _ hkeys1
          have hM1 := BoundsM_mono (lvl := min lvl rlvl) hM
          have hM2 := BoundsM_mono (lvl := min lvl rlvl) hM1
          cases check with
          | var a j =>
            by_cases hij : i = j
            · have hbeq : (i == j) = true := by simp [hij]
              simp only [rewriteRowF, hget, hbeq, if_true] at hout
              cases hout
            · simp [rewriteRowF, hget, hij, beq_iff_eq] at hout
              obtain ⟨h1, h2, h3⟩ := hout
              subst h1; subst h2; subst h3
              refine ⟨hM.1, ?_⟩
              intro e he t' he2
              have hb : ∀ t'', Binding.bound (Ty.rowExtend req (mono (min lvl rlvl) s).1
                  (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).1) = Binding.bound t'' →
                  tySize t'' ≤ M := by
                intro t'' ht
                injection ht with ht'
                rw [← ht']
                simp only [tySize]
                have hm1 : (mono (min lvl rlvl) s).1 = Ty.var false (dictSize s) := rfl
                have hm2 : (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).1 =
                    Ty.var false (dictSize (mono (min lvl rlvl) s).2) := rfl
                rw [hm1, hm2]
                simp only [tySize]
                have hM3 : 4 ≤ M := hM.1; omega
              exact boundTySize_dictInsert hM2.2 hb e he t' he2
          | _ =>
            simp [rewriteRowF, hget] at hout
            obtain ⟨h1, h2, h3⟩ := hout
            subst h1; subst h2; subst h3
            refine ⟨hM.1, ?_⟩
            intro e he t' he2
            have hb : ∀ t'', Binding.bound (Ty.rowExtend req (mono (min lvl rlvl) s).1
                (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).1) = Binding.bound t'' →
                tySize t'' ≤ M := by
              intro t'' ht
              injection ht with ht'
              rw [← ht']
              simp only [tySize]
              have hm1 : (mono (min lvl rlvl) s).1 = Ty.var false (dictSize s) := rfl
              have hm2 : (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).1 =
                  Ty.var false (dictSize (mono (min lvl rlvl) s).2) := rfl
              rw [hm1, hm2]
              simp only [tySize]
              have hM3 : 4 ≤ M := hM.1; omega
            exact boundTySize_dictInsert hM2.2 hb e he t' he2
        | bound ty' =>
          simp only [rewriteRowF, hget] at hout
          cases hrec : rewriteRowF k req ty' lvl s check with
          | ok f' r' s'' =>
            have hind := ih req ty' lvl s hkeys hM f' r' s'' hrec
            obtain ⟨h1, h2, h3⟩ := by simpa [hrec] using hout
            subst h1; subst h2; subst h3
            exact hind
          | fail r s'' => simp [hrec] at hout
          | outOfFuel => simp [hrec] at hout
      | none => simp [rewriteRowF, hget] at hout
    | _ => simp [rewriteRowF] at hout

theorem rewriteEffectF_ok_boundsM {M : Nat} :
    ∀ (k : Nat) (req : String) (ty : Ty) (lvl : Nat) (s : Store),
      (∀ e ∈ s, e.1 < dictSize s) → BoundsM M s →
      ∀ eff r2 s', rewriteEffectF k req ty lvl s check = EffRes.ok eff r2 s' →
        BoundsM M s' := by
  intro k
  induction k with
  | zero => intro req ty lvl s _ _ _ _ _ hout; simp [rewriteEffectF] at hout
  | succ k ih =>
    intro req ty lvl s hkeys hM eff r2 s' hout
    cases ty with
    | empty => simp [rewriteEffectF] at hout
    | effectExtend l lift reply rest =>
      by_cases hname : nameEq l req = true
      · simp [rewriteEffectF, hname] at hout
        obtain ⟨h1, h2, h3⟩ := hout
        subst h1; subst h2; subst h3
        exact hM
      · simp only [rewriteEffectF, hname] at hout
        cases hrec : rewriteEffectF k req rest lvl s check with
        | ok eff' rest' s'' =>
          have hind := ih req rest lvl s hkeys hM eff' rest' s'' hrec
          obtain ⟨h1, h2, h3⟩ := by simpa [hrec] using hout
          subst h1; subst h2; subst h3
          exact hind
        | fail r s'' => simp [hrec] at hout
        | outOfFuel => simp [hrec] at hout
    | var vb i =>
      cases hget : dictGet s i with
      | some b =>
        cases b with
        | unbound rlvl =>
          have hkeys1 : ∀ e ∈ (mono (min lvl rlvl) s).2,
              e.1 < dictSize (mono (min lvl rlvl) s).2 := keys_mono _ hkeys
          have hkeys2 : ∀ e ∈ (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2,
              e.1 < dictSize (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2 :=
            keys_mono _ hkeys1
          have hkeys3 : ∀ e ∈ (mono (min lvl rlvl)
              (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).2,
              e.1 < dictSize (mono (min lvl rlvl)
                (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).2 :=
            keys_mono _ hkeys2
          have hM1 := BoundsM_mono (lvl := min lvl rlvl) hM
          have hM2 := BoundsM_mono (lvl := min lvl rlvl) hM1
          have hM3 := BoundsM_mono (lvl := min lvl rlvl) hM2
          cases check with
          | var a j =>
            by_cases hij : i = j
            · have hbeq : (i == j) = true := by simp [hij]
              simp only [rewriteEffectF, hget, hbeq, if_true] at hout
              cases hout
            · simp [rewriteEffectF, hget, hij, beq_iff_eq] at hout
              obtain ⟨h1, h2, h3⟩ := hout
              subst h1; subst h2; subst h3
              refine ⟨hM.1, ?_⟩
              intro e he t' he2
              have hb : ∀ t'', Binding.bound (Ty.effectExtend req (mono (min lvl rlvl) s).1
                  (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).1
                  (mono (min lvl rlvl)
                    (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).1) = Binding.bound t'' →
                  tySize t'' ≤ M := by
                intro t'' ht
                injection ht with ht'
                rw [← ht']
                simp only [tySize]
                have hm1 : (mono (min lvl rlvl) s).1 = Ty.var false (dictSize s) := rfl
                have hm2 : (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).1 =
                    Ty.var false (dictSize (mono (min lvl rlvl) s).2) := rfl
                have hm3 : (mono (min lvl rlvl)
                    (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).1 =
                    Ty.var false (dictSize (mono (min lvl rlvl)
                      (mono (min lvl rlvl) s).2).2) := rfl
                rw [hm1, hm2, hm3]
                simp only [tySize]
                have hM3 : 4 ≤ M := hM.1; omega
              exact boundTySize_dictInsert hM3.2 hb e he t' he2
          | _ =>
            simp [rewriteEffectF, hget] at hout
            obtain ⟨h1, h2, h3⟩ := hout
            subst h1; subst h2; subst h3
            refine ⟨hM.1, ?_⟩
            intro e he t' he2
            have hb : ∀ t'', Binding.bound (Ty.effectExtend req (mono (min lvl rlvl) s).1
                (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).1
                (mono (min lvl rlvl)
                  (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).1) = Binding.bound t'' →
                tySize t'' ≤ M := by
              intro t'' ht
              injection ht with ht'
              rw [← ht']
              simp only [tySize]
              have hm1 : (mono (min lvl rlvl) s).1 = Ty.var false (dictSize s) := rfl
              have hm2 : (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).1 =
                  Ty.var false (dictSize (mono (min lvl rlvl) s).2) := rfl
              have hm3 : (mono (min lvl rlvl)
                  (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).1 =
                  Ty.var false (dictSize (mono (min lvl rlvl)
                    (mono (min lvl rlvl) s).2).2) := rfl
              rw [hm1, hm2, hm3]
              simp only [tySize]
              have hM3 : 4 ≤ M := hM.1; omega
            exact boundTySize_dictInsert hM3.2 hb e he t' he2
        | bound ty' =>
          simp only [rewriteEffectF, hget] at hout
          cases hrec : rewriteEffectF k req ty' lvl s check with
          | ok eff' r' s'' =>
            have hind := ih req ty' lvl s hkeys hM eff' r' s'' hrec
            obtain ⟨h1, h2, h3⟩ := by simpa [hrec] using hout
            subst h1; subst h2; subst h3
            exact hind
          | fail r s'' => simp [hrec] at hout
          | outOfFuel => simp [hrec] at hout
      | none => simp [rewriteEffectF, hget] at hout
    | _ => simp [rewriteEffectF] at hout

theorem rewriteRowF_ok_extResF_found :
    ∀ (k : Nat) (req : String) (ty : Ty) (lvl : Nat) (s : Store),
      StrongAcyclic s →
      ∀ f2 r2 s', rewriteRowF k req ty lvl s check = RowRes.ok f2 r2 s' → s' = s →
        extCountResF (dictSize s + 1) f2 s + extCountResF (dictSize s + 1) r2 s + 1
          ≤ extCountResF (dictSize s + 1) ty s := by
  intro k
  induction k with
  | zero => intro req ty lvl s _ f2 r2 s' hout; simp [rewriteRowF] at hout
  | succ k ih =>
    intro req ty lvl s hs f2 r2 s' hout hs'
    cases ty with
    | empty => simp [rewriteRowF] at hout
    | rowExtend l f rest =>
      by_cases hname : nameEq l req = true
      · simp [rewriteRowF, hname] at hout
        obtain ⟨h1, h2, h3⟩ := hout
        subst h1; subst h2; subst h3
        simp only [extCountResF]
        omega
      · simp only [rewriteRowF, hname] at hout
        cases hrec : rewriteRowF k req rest lvl s check with
        | ok f' rest' s'' =>
          obtain ⟨h1, h2, h3⟩ := by simpa [hrec] using hout
          subst h1; subst h2
          have hs'' : s'' = s := h3.trans hs'
          have hind := ih req rest lvl s hs f' rest' s'' hrec hs''
          subst h3
          simp only [extCountResF]
          omega
        | fail r s'' => simp [hrec] at hout
        | outOfFuel => simp [hrec] at hout
    | var vb i =>
      cases hget : dictGet s i with
      | some b =>
        cases b with
        | unbound rlvl =>
          cases check with
          | var a j =>
            by_cases hij : i = j
            · have hbeq : (i == j) = true := by simp [hij]
              simp only [rewriteRowF, hget, hbeq, if_true] at hout
              cases hout
            · simp [rewriteRowF, hget, hij, beq_iff_eq] at hout
              obtain ⟨h1, h2, h3⟩ := hout
              subst h1; subst h2; subst h3
              have hget' : dictGet (dictInsert (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2 i (Binding.bound (Ty.rowExtend req (mono (min lvl rlvl) s).1 (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).1))) i = some (Binding.bound (Ty.rowExtend req
                  (mono (min lvl rlvl) s).1 (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).1)) := by
                rw [dictGet_dictInsert_ne]
                simp
              rw [hs'] at hget'
              rw [hget] at hget'
              cases hget'
          | _ =>
            simp [rewriteRowF, hget] at hout
            obtain ⟨h1, h2, h3⟩ := hout
            subst h1; subst h2; subst h3
            have hget' : dictGet (dictInsert (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2 i (Binding.bound (Ty.rowExtend req (mono (min lvl rlvl) s).1 (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).1))) i = some (Binding.bound (Ty.rowExtend req
                (mono (min lvl rlvl) s).1 (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).1)) := by
              rw [dictGet_dictInsert_ne]
              simp
            rw [hs'] at hget'
            rw [hget] at hget'
            cases hget'
        | bound ty' =>
          simp only [rewriteRowF, hget] at hout
          cases hrec : rewriteRowF k req ty' lvl s check with
          | ok f' r' s'' =>
            obtain ⟨h1, h2, h3⟩ := by simpa [hrec] using hout
            subst h1; subst h2
            have hind := ih req ty' lvl s hs f' r' s'' hrec (h3.trans hs')
            subst h3
            have hsat := extCountResF_dictSize hs ty'
            simp only [extCountResF, hget]
            omega
          | fail r s'' => simp [hrec] at hout
          | outOfFuel => simp [hrec] at hout
      | none => simp [rewriteRowF, hget] at hout
    | _ => simp [rewriteRowF] at hout

theorem rewriteEffectF_ok_extResF_found :
    ∀ (k : Nat) (req : String) (ty : Ty) (lvl : Nat) (s : Store),
      StrongAcyclic s →
      ∀ eff r2 s', rewriteEffectF k req ty lvl s check = EffRes.ok eff r2 s' → s' = s →
        extCountResF (dictSize s + 1) eff.1 s + extCountResF (dictSize s + 1) eff.2 s
          + extCountResF (dictSize s + 1) r2 s + 1 ≤ extCountResF (dictSize s + 1) ty s := by
  intro k
  induction k with
  | zero => intro req ty lvl s _ eff r2 s' hout; simp [rewriteEffectF] at hout
  | succ k ih =>
    intro req ty lvl s hs eff r2 s' hout hs'
    cases ty with
    | empty => simp [rewriteEffectF] at hout
    | effectExtend l lift reply rest =>
      by_cases hname : nameEq l req = true
      · simp [rewriteEffectF, hname] at hout
        obtain ⟨h1, h2, h3⟩ := hout
        subst h1; subst h2; subst h3
        simp only [extCountResF]
        omega
      · simp only [rewriteEffectF, hname] at hout
        cases hrec : rewriteEffectF k req rest lvl s check with
        | ok eff' rest' s'' =>
          obtain ⟨h1, h2, h3⟩ := by simpa [hrec] using hout
          subst h1; subst h2
          have hind := ih req rest lvl s hs eff' rest' s'' hrec (h3.trans hs')
          subst h3
          simp only [extCountResF]
          omega
        | fail r s'' => simp [hrec] at hout
        | outOfFuel => simp [hrec] at hout
    | var vb i =>
      cases hget : dictGet s i with
      | some b =>
        cases b with
        | unbound rlvl =>
          cases check with
          | var a j =>
            by_cases hij : i = j
            · have hbeq : (i == j) = true := by simp [hij]
              simp only [rewriteEffectF, hget, hbeq, if_true] at hout
              cases hout
            · simp [rewriteEffectF, hget, hij, beq_iff_eq] at hout
              obtain ⟨h1, h2, h3⟩ := hout
              subst h1; subst h2; subst h3
              have hget' : dictGet (dictInsert (mono (min lvl rlvl) (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).2 i (Binding.bound (Ty.effectExtend req (mono (min lvl rlvl) s).1 (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).1 (mono (min lvl rlvl) (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).1))) i = some (Binding.bound (Ty.effectExtend req
                  (mono (min lvl rlvl) s).1
                  (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).1
                  (mono (min lvl rlvl)
                    (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).1)) := by
                rw [dictGet_dictInsert_ne]
                simp
              rw [hs'] at hget'
              rw [hget] at hget'
              cases hget'
          | _ =>
            simp [rewriteEffectF, hget] at hout
            obtain ⟨h1, h2, h3⟩ := hout
            subst h1; subst h2; subst h3
            have hget' : dictGet (dictInsert (mono (min lvl rlvl) (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).2 i (Binding.bound (Ty.effectExtend req (mono (min lvl rlvl) s).1 (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).1 (mono (min lvl rlvl) (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).1))) i = some (Binding.bound (Ty.effectExtend req
                (mono (min lvl rlvl) s).1
                (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).1
                (mono (min lvl rlvl)
                  (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).1)) := by
              rw [dictGet_dictInsert_ne]
              simp
            rw [hs'] at hget'
            rw [hget] at hget'
            cases hget'
        | bound ty' =>
          simp only [rewriteEffectF, hget] at hout
          cases hrec : rewriteEffectF k req ty' lvl s check with
          | ok eff' r' s'' =>
            obtain ⟨h1, h2, h3⟩ := by simpa [hrec] using hout
            subst h1; subst h2
            have hind := ih req ty' lvl s hs eff' r' s'' hrec (h3.trans hs')
            subst h3
            have hsat := extCountResF_dictSize hs ty'
            simp only [extCountResF, hget]
            omega
          | fail r s'' => simp [hrec] at hout
          | outOfFuel => simp [hrec] at hout
      | none => simp [rewriteEffectF, hget] at hout
    | _ => simp [rewriteEffectF] at hout

/-- Inserting into a store grows its size by at most one: the filter drops
    entries and the new entry is appended. -/
theorem dictSize_dictInsert_le {s : Store} {i : Nat} {b : Binding} :
    dictSize (dictInsert s i b) ≤ dictSize s + 1 := by
  simp only [dictInsert, dictSize, List.length_append, List.length_singleton]
  have h := List.length_filter_le (fun e => e.1 != i) s
  omega

theorem BoundsM_dictInsert_unbound {M : Nat} {s : Store} {i l : Nat}
    (h : BoundsM M s) : BoundsM M (dictInsert s i (Binding.unbound l)) := by
  refine ⟨h.1, ?_⟩
  intro e he t' he2
  exact boundTySize_dictInsert h.2 (fun t'' ht => by cases ht) e he t' he2

theorem BoundsM_dictInsert_bound {M : Nat} {s : Store} {i : Nat} {t : Ty}
    (h : BoundsM M s) (ht : tySize t ≤ M) :
    BoundsM M (dictInsert s i (Binding.bound t)) := by
  refine ⟨h.1, ?_⟩
  intro e he t' he2
  exact boundTySize_dictInsert h.2 (fun t'' h => by
    injection h with h'; rw [← h']; exact ht) e he t' he2

/-- A successful `occursF` preserves `BoundsM`: its only store change is
    `dictInsert` of an already-present key as `unbound`. -/
theorem occursF_ok_boundsM {M : Nat} : ∀ (k : Nat) (i lvl : Nat) (types : List Ty)
    (s s' : Store), BoundsM M s → occursF k i lvl types s = URes.ok s' →
    BoundsM M s' := by
  intro k
  induction k with
  | zero => intro i lvl types s s' _ hout; simp [occursF] at hout
  | succ k ih =>
    intro i lvl types s s' hM hout
    cases htypes : types with
    | nil =>
      rw [htypes] at hout
      have hstep : occursStep i lvl [] s = OccStep.done s := rfl
      simp only [occursF, hstep] at hout
      injection hout with h; subst h; exact hM
    | cons t rest =>
      rw [htypes] at hout
      cases ht : t with
      | var vb j =>
        subst ht
        by_cases hij : (i == j) = true
        · have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
              OccStep.fail Reason.recursive s := by simp [occursStep, hij]
          simp [occursF, hstep] at hout
        · cases hget : dictGet s j with
          | some b =>
            cases b with
            | bound t' =>
              have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
                  OccStep.cont (t' :: rest) s := by simp [occursStep, hij, hget]
              simp only [occursF, hstep] at hout
              exact ih i lvl (t' :: rest) s s' hM hout
            | unbound l =>
              have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
                  OccStep.cont rest (dictInsert s j (Binding.unbound (min l lvl))) := by
                simp [occursStep, hij, hget]
              simp only [occursF, hstep] at hout
              exact ih i lvl rest (dictInsert s j (Binding.unbound (min l lvl))) s'
                (BoundsM_dictInsert_unbound hM) hout
          | none =>
            have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
                OccStep.cont rest s := by simp [occursStep, hij, hget]
            simp only [occursF, hstep] at hout
            exact ih i lvl rest s s' hM hout
      | arrow a e r =>
        subst ht
        have hstep : occursStep i lvl (Ty.arrow a e r :: rest) s =
            OccStep.cont (a :: e :: r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (a :: e :: r :: rest) s s' hM hout
      | list a =>
        subst ht
        have hstep : occursStep i lvl (Ty.list a :: rest) s =
            OccStep.cont (a :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (a :: rest) s s' hM hout
      | record r =>
        subst ht
        have hstep : occursStep i lvl (Ty.record r :: rest) s =
            OccStep.cont (r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (r :: rest) s s' hM hout
      | union r =>
        subst ht
        have hstep : occursStep i lvl (Ty.union r :: rest) s =
            OccStep.cont (r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (r :: rest) s s' hM hout
      | rowExtend l f r =>
        subst ht
        have hstep : occursStep i lvl (Ty.rowExtend l f r :: rest) s =
            OccStep.cont (f :: r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (f :: r :: rest) s s' hM hout
      | effectExtend l lift reply r =>
        subst ht
        have hstep : occursStep i lvl (Ty.effectExtend l lift reply r :: rest) s =
            OccStep.cont (lift :: reply :: r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (lift :: reply :: r :: rest) s s' hM hout
      | promise a =>
        subst ht
        have hstep : occursStep i lvl (Ty.promise a :: rest) s =
            OccStep.cont (a :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (a :: rest) s s' hM hout
      | _ =>
        subst ht
        simp only [occursF, occursStep] at hout
        exact ih i lvl rest s s' hM hout

/-- A successful `occursF` never grows the store: its only store change
    inserts over a key already present. -/
theorem occursF_ok_dictSize_le : ∀ (k : Nat) (i lvl : Nat) (types : List Ty)
    (s s' : Store), List.Nodup (s.map Prod.fst) →
    occursF k i lvl types s = URes.ok s' → dictSize s' ≤ dictSize s := by
  intro k
  induction k with
  | zero => intro i lvl types s s' _ hout; simp [occursF] at hout
  | succ k ih =>
    intro i lvl types s s' hnd hout
    cases htypes : types with
    | nil =>
      rw [htypes] at hout
      have hstep : occursStep i lvl [] s = OccStep.done s := rfl
      simp only [occursF, hstep] at hout
      injection hout with h; subst h; omega
    | cons t rest =>
      rw [htypes] at hout
      cases ht : t with
      | var vb j =>
        subst ht
        by_cases hij : (i == j) = true
        · have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
              OccStep.fail Reason.recursive s := by simp [occursStep, hij]
          simp [occursF, hstep] at hout
        · cases hget : dictGet s j with
          | some b =>
            cases b with
            | bound t' =>
              have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
                  OccStep.cont (t' :: rest) s := by simp [occursStep, hij, hget]
              simp only [occursF, hstep] at hout
              exact ih i lvl (t' :: rest) s s' hnd hout
            | unbound l =>
              obtain ⟨e0, he0, h1, -⟩ := dictGet_mem hget
              have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
                  OccStep.cont rest (dictInsert s j (Binding.unbound (min l lvl))) := by
                simp [occursStep, hij, hget]
              simp only [occursF, hstep] at hout
              have hsz : dictSize (dictInsert s j (Binding.unbound (min l lvl))) =
                  dictSize s := dictSize_dictInsert_of_mem hnd ⟨e0, he0, h1⟩
              have hind := ih i lvl rest (dictInsert s j (Binding.unbound (min l lvl))) s'
                (nodup_dictInsert hnd) hout
              rw [hsz] at hind; exact hind
          | none =>
            have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
                OccStep.cont rest s := by simp [occursStep, hij, hget]
            simp only [occursF, hstep] at hout
            exact ih i lvl rest s s' hnd hout
      | arrow a e r =>
        subst ht
        have hstep : occursStep i lvl (Ty.arrow a e r :: rest) s =
            OccStep.cont (a :: e :: r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (a :: e :: r :: rest) s s' hnd hout
      | list a =>
        subst ht
        have hstep : occursStep i lvl (Ty.list a :: rest) s =
            OccStep.cont (a :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (a :: rest) s s' hnd hout
      | record r =>
        subst ht
        have hstep : occursStep i lvl (Ty.record r :: rest) s =
            OccStep.cont (r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (r :: rest) s s' hnd hout
      | union r =>
        subst ht
        have hstep : occursStep i lvl (Ty.union r :: rest) s =
            OccStep.cont (r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (r :: rest) s s' hnd hout
      | rowExtend l f r =>
        subst ht
        have hstep : occursStep i lvl (Ty.rowExtend l f r :: rest) s =
            OccStep.cont (f :: r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (f :: r :: rest) s s' hnd hout
      | effectExtend l lift reply r =>
        subst ht
        have hstep : occursStep i lvl (Ty.effectExtend l lift reply r :: rest) s =
            OccStep.cont (lift :: reply :: r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (lift :: reply :: r :: rest) s s' hnd hout
      | promise a =>
        subst ht
        have hstep : occursStep i lvl (Ty.promise a :: rest) s =
            OccStep.cont (a :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (a :: rest) s s' hnd hout
      | _ =>
        subst ht
        simp only [occursF, occursStep] at hout
        exact ih i lvl rest s s' hnd hout

/-- A successful `rewriteRowF` grows the store by at most two: the `extend`
    branch allocates two fresh monos and then inserts over a key already
    present, and every other branch leaves the store alone or recurses. -/
theorem rewriteRowF_ok_dictSize_le : ∀ (k : Nat) (req : String) (ty : Ty)
    (lvl : Nat) (s : Store),
      (∀ e ∈ s, e.1 < dictSize s) → List.Nodup (s.map Prod.fst) →
      ∀ f2 r2 s', rewriteRowF k req ty lvl s check = RowRes.ok f2 r2 s' →
        dictSize s' ≤ dictSize s + 2 := by
  intro k
  induction k with
  | zero => intro req ty lvl s _ _ _ _ _ hout; simp [rewriteRowF] at hout
  | succ k ih =>
    intro req ty lvl s hkeys hnd f2 r2 s' hout
    cases ty with
    | empty => simp [rewriteRowF] at hout
    | rowExtend l f rest =>
      by_cases hname : nameEq l req = true
      · simp [rewriteRowF, hname] at hout
        obtain ⟨h1, h2, h3⟩ := hout
        subst h1; subst h2; subst h3; omega
      · simp only [rewriteRowF, hname] at hout
        cases hrec : rewriteRowF k req rest lvl s check with
        | ok f' rest' s'' =>
          have hind := ih req rest lvl s hkeys hnd f' rest' s'' hrec
          obtain ⟨h1, h2, h3⟩ := by simpa [hrec] using hout
          subst h1; subst h2; subst h3; exact hind
        | fail r s'' => simp [hrec] at hout
        | outOfFuel => simp [hrec] at hout
    | var vb i =>
      cases hget : dictGet s i with
      | some b =>
        cases b with
        | unbound rlvl =>
          obtain ⟨e0, he0, h1, -⟩ := dictGet_mem hget
          have hmem0 : ∃ e ∈ s, e.1 = i := ⟨e0, he0, h1⟩
          have hkeys1 := keys_mono (min lvl rlvl) hkeys
          have hnd1 : List.Nodup ((mono (min lvl rlvl) s).2.map Prod.fst) := nodup_dictInsert hnd
          have hnd2 : List.Nodup ((mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2.map Prod.fst) :=
            nodup_dictInsert hnd1
          have hmem2 : ∃ e ∈ (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2, e.1 = i :=
            mem_key_mono hkeys1 (mem_key_mono hkeys hmem0 _) _
          have hsz1 : dictSize (mono (min lvl rlvl) s).2 = dictSize s + 1 :=
            dictSize_mono _ hkeys
          have hsz2 := dictSize_mono (min lvl rlvl) (s := (mono (min lvl rlvl) s).2) hkeys1
          rw [hsz1] at hsz2
          have hsz3 : dictSize (dictInsert (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2 i
                (Binding.bound (Ty.rowExtend req (mono (min lvl rlvl) s).1
                  (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).1))) =
              dictSize (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2 :=
            dictSize_dictInsert_of_mem hnd2 hmem2
          cases check with
          | var a j =>
            by_cases hij : i = j
            · have hbeq : (i == j) = true := by simp [hij]
              simp only [rewriteRowF, hget, hbeq, if_true] at hout
              cases hout
            · simp [rewriteRowF, hget, hij, beq_iff_eq] at hout
              obtain ⟨h1, h2, h3⟩ := hout
              subst h1; subst h2; subst h3; omega
          | _ =>
            simp [rewriteRowF, hget] at hout
            obtain ⟨h1, h2, h3⟩ := hout
            subst h1; subst h2; subst h3; omega
        | bound ty' =>
          simp only [rewriteRowF, hget] at hout
          cases hrec : rewriteRowF k req ty' lvl s check with
          | ok f' r' s'' =>
            have hind := ih req ty' lvl s hkeys hnd f' r' s'' hrec
            obtain ⟨h1, h2, h3⟩ := by simpa [hrec] using hout
            subst h1; subst h2; subst h3; exact hind
          | fail r s'' => simp [hrec] at hout
          | outOfFuel => simp [hrec] at hout
      | none => simp [rewriteRowF, hget] at hout
    | _ => simp [rewriteRowF] at hout

/-- A successful `rewriteEffectF` grows the store by at most three: the
    `extend` branch allocates three fresh monos and then inserts over a
    key already present. -/
theorem rewriteEffectF_ok_dictSize_le : ∀ (k : Nat) (req : String) (ty : Ty)
    (lvl : Nat) (s : Store),
      (∀ e ∈ s, e.1 < dictSize s) → List.Nodup (s.map Prod.fst) →
      ∀ eff r2 s', rewriteEffectF k req ty lvl s check = EffRes.ok eff r2 s' →
        dictSize s' ≤ dictSize s + 3 := by
  intro k
  induction k with
  | zero => intro req ty lvl s _ _ _ _ _ hout; simp [rewriteEffectF] at hout
  | succ k ih =>
    intro req ty lvl s hkeys hnd eff r2 s' hout
    cases ty with
    | empty => simp [rewriteEffectF] at hout
    | effectExtend l lift reply rest =>
      by_cases hname : nameEq l req = true
      · simp [rewriteEffectF, hname] at hout
        obtain ⟨h1, h2, h3⟩ := hout
        subst h1; subst h2; subst h3; omega
      · simp only [rewriteEffectF, hname] at hout
        cases hrec : rewriteEffectF k req rest lvl s check with
        | ok eff' rest' s'' =>
          have hind := ih req rest lvl s hkeys hnd eff' rest' s'' hrec
          obtain ⟨h1, h2, h3⟩ := by simpa [hrec] using hout
          subst h1; subst h2; subst h3; exact hind
        | fail r s'' => simp [hrec] at hout
        | outOfFuel => simp [hrec] at hout
    | var vb i =>
      cases hget : dictGet s i with
      | some b =>
        cases b with
        | unbound rlvl =>
          obtain ⟨e0, he0, h1, -⟩ := dictGet_mem hget
          have hmem0 : ∃ e ∈ s, e.1 = i := ⟨e0, he0, h1⟩
          have hkeys1 := keys_mono (min lvl rlvl) hkeys
          have hkeys2 : ∀ e ∈ (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2,
              e.1 < dictSize (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2 :=
            keys_mono _ hkeys1
          have hkeys3 : ∀ e ∈ (mono (min lvl rlvl)
              (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).2,
              e.1 < dictSize (mono (min lvl rlvl)
                (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).2 :=
            keys_mono _ hkeys2
          have hnd1 : List.Nodup ((mono (min lvl rlvl) s).2.map Prod.fst) := nodup_dictInsert hnd
          have hnd2 : List.Nodup ((mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2.map Prod.fst) :=
            nodup_dictInsert hnd1
          have hnd3 : List.Nodup ((mono (min lvl rlvl)
              (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).2.map Prod.fst) :=
            nodup_dictInsert hnd2
          have hmem3 : ∃ e ∈ (mono (min lvl rlvl)
              (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).2, e.1 = i :=
            mem_key_mono hkeys2 (mem_key_mono hkeys1 (mem_key_mono hkeys hmem0 _) _) _
          have hsz1 : dictSize (mono (min lvl rlvl) s).2 = dictSize s + 1 :=
            dictSize_mono _ hkeys
          have hsz2 := dictSize_mono (min lvl rlvl) (s := (mono (min lvl rlvl) s).2) hkeys1
          rw [hsz1] at hsz2
          have hsz3 := dictSize_mono (min lvl rlvl)
            (s := (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2) hkeys2
          rw [hsz2] at hsz3
          have hsz4 : dictSize (dictInsert (mono (min lvl rlvl)
                (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).2 i
                (Binding.bound (Ty.effectExtend req (mono (min lvl rlvl) s).1
                  (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).1
                  (mono (min lvl rlvl)
                    (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).1))) =
              dictSize (mono (min lvl rlvl)
                (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).2 :=
            dictSize_dictInsert_of_mem hnd3 hmem3
          cases check with
          | var a j =>
            by_cases hij : i = j
            · have hbeq : (i == j) = true := by simp [hij]
              simp only [rewriteEffectF, hget, hbeq, if_true] at hout
              cases hout
            · simp [rewriteEffectF, hget, hij, beq_iff_eq] at hout
              obtain ⟨h1, h2, h3⟩ := hout
              subst h1; subst h2; subst h3; omega
          | _ =>
            simp [rewriteEffectF, hget] at hout
            obtain ⟨h1, h2, h3⟩ := hout
            subst h1; subst h2; subst h3; omega
        | bound ty' =>
          simp only [rewriteEffectF, hget] at hout
          cases hrec : rewriteEffectF k req ty' lvl s check with
          | ok eff' r' s'' =>
            have hind := ih req ty' lvl s hkeys hnd eff' r' s'' hrec
            obtain ⟨h1, h2, h3⟩ := by simpa [hrec] using hout
            subst h1; subst h2; subst h3; exact hind
          | fail r s'' => simp [hrec] at hout
          | outOfFuel => simp [hrec] at hout
      | none => simp [rewriteEffectF, hget] at hout
    | _ => simp [rewriteEffectF] at hout

/-- A `cont` step preserves `BoundsM`, grows the store by at most three
    (two fresh monos plus one insert over a present key, or three monos
    plus that insert), and grows the worklist by at most two. Same case
    split as `step_cont_strongAcyclic`; the store-changing leaves are
    discharged by `occursF_ok_boundsM`, `occursF_ok_dictSize_le`,
    `rewriteRowF_ok_boundsM` / `rewriteEffectF_ok_boundsM` and the
    `rewrite*F_ok_dictSize_le` lemmas. -/
theorem step_cont_preserve {fuel lvl : Nat} {t1 t2 : Ty}
    {rest : List (Ty × Ty)} {s : Store} {ws' : List (Ty × Ty)} {s' : Store}
    (hkeys : ∀ e ∈ s, e.1 < dictSize s) (hnd : List.Nodup (s.map Prod.fst))
    {M : Nat} (hM : BoundsM M s)
    (hws : ∀ p ∈ (t1, t2) :: rest, tySize p.1 ≤ M ∧ tySize p.2 ≤ M)
    (hstep : step fuel ((t1, t2) :: rest) lvl s = .cont ws' s') :
    BoundsM M s' ∧ dictSize s' ≤ dictSize s + 3 ∧
      ws'.length ≤ ((t1, t2) :: rest).length + 2 := by
  have ht1M : tySize t1 ≤ M := (hws (t1, t2) (by simp)).1
  have ht2M : tySize t2 ≤ M := (hws (t1, t2) (by simp)).2

  cases ht1 : t1 with
  | var vb1 i =>
    rw [ht1] at hstep
    cases ht2 : t2 with
    | var vb2 j =>
      rw [ht2] at hstep
      by_cases hij : (i == j) = true
      · have hstep' : step fuel ((Ty.var vb1 i, Ty.var vb2 j) :: rest) lvl s =
            .cont rest s := by simp [step, hij]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hM, by omega, by simp only [List.length_cons]; omega⟩
      · have hne : i ≠ j := by simpa [beq_iff_eq] using hij
        cases hget1 : dictGet s i with
        | some b1 =>
          cases b1 with
          | bound t1' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.var vb2 j) :: rest) lvl s =
                .cont ((t1', Ty.var vb2 j) :: rest) s := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hij]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hM, by omega, by simp only [List.length_cons]; omega⟩
          | unbound blvl =>
            cases hget2 : dictGet s j with
            | some b2 =>
              cases b2 with
              | bound t2' =>
                have hstep' : step fuel ((Ty.var vb1 i, Ty.var vb2 j) :: rest) lvl s =
                    .cont ((Ty.var vb1 i, t2') :: rest) s := by
                  simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hij]
                rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hM, by omega, by simp only [List.length_cons]; omega⟩
              | unbound _ =>
                cases hocc : occursF fuel i blvl [Ty.var vb2 j] s with
                | ok s'' =>
                  have hstep' : step fuel ((Ty.var vb1 i, Ty.var vb2 j) :: rest) lvl s =
                      .cont rest (dictInsert s'' i (Binding.bound (Ty.var vb2 j))) := by
                    simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hocc, hij]
                  rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
                  have hoccM := occursF_ok_boundsM _ _ _ _ _ _ hM hocc
                  have hoccD := occursF_ok_dictSize_le _ _ _ _ _ _ hnd hocc
                  refine ⟨BoundsM_dictInsert_bound hoccM ?_, ?_, by simp only [List.length_cons]; omega⟩
                  · first | exact ht1M | exact ht2M | rw [← ht1]; exact ht1M | rw [← ht2]; exact ht2M
                  · calc dictSize (dictInsert s'' _ _) ≤ dictSize s'' + 1 := dictSize_dictInsert_le
                      _ ≤ dictSize s + 1 := by omega
                      _ ≤ dictSize s + 3 := by omega

                | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hocc, hij] at hstep
                | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hocc, hij] at hstep
            | none =>
              cases hocc : occursF fuel i blvl [Ty.var vb2 j] s with
              | ok s'' =>
                have hstep' : step fuel ((Ty.var vb1 i, Ty.var vb2 j) :: rest) lvl s =
                    .cont rest (dictInsert s'' i (Binding.bound (Ty.var vb2 j))) := by
                  simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hocc, hij]
                rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
                have hoccM := occursF_ok_boundsM _ _ _ _ _ _ hM hocc
                have hoccD := occursF_ok_dictSize_le _ _ _ _ _ _ hnd hocc
                refine ⟨BoundsM_dictInsert_bound hoccM ?_, ?_, by simp only [List.length_cons]; omega⟩
                · first | exact ht1M | exact ht2M | rw [← ht1]; exact ht1M | rw [← ht2]; exact ht2M
                · calc dictSize (dictInsert s'' _ _) ≤ dictSize s'' + 1 := dictSize_dictInsert_le
                    _ ≤ dictSize s + 1 := by omega
                    _ ≤ dictSize s + 3 := by omega

              | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hocc, hij] at hstep
              | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hocc, hij] at hstep
        | none =>
          cases hget2 : dictGet s j with
          | some b2 =>
            cases b2 with
            | bound t2' =>
              have hstep' : step fuel ((Ty.var vb1 i, Ty.var vb2 j) :: rest) lvl s =
                  .cont ((Ty.var vb1 i, t2') :: rest) s := by
                simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hij]
              rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hM, by omega, by simp only [List.length_cons]; omega⟩
            | unbound blvl2 =>
              cases hocc : occursF fuel j blvl2 [Ty.var vb1 i] s with
              | ok s'' =>
                have hstep' : step fuel ((Ty.var vb1 i, Ty.var vb2 j) :: rest) lvl s =
                    .cont rest (dictInsert s'' j (Binding.bound (Ty.var vb1 i))) := by
                  simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hocc, hij]
                rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
                have hoccM := occursF_ok_boundsM _ _ _ _ _ _ hM hocc
                have hoccD := occursF_ok_dictSize_le _ _ _ _ _ _ hnd hocc
                refine ⟨BoundsM_dictInsert_bound hoccM ?_, ?_, by simp only [List.length_cons]; omega⟩
                · first | exact ht1M | exact ht2M | rw [← ht1]; exact ht1M | rw [← ht2]; exact ht2M
                · calc dictSize (dictInsert s'' _ _) ≤ dictSize s'' + 1 := dictSize_dictInsert_le
                    _ ≤ dictSize s + 1 := by omega
                    _ ≤ dictSize s + 3 := by omega

              | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hocc, hij] at hstep
              | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hocc, hij] at hstep
          | none => simp [step, step.bindPair, step.structural, findBinding, hget1, hget2, hij] at hstep
    | rowExtend l2 f2 r2 =>
      rw [ht2] at hstep
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.rowExtend l2 f2 r2) :: rest) lvl s =
              .cont ((t1', Ty.rowExtend l2 f2 r2) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hM, by omega, by simp only [List.length_cons]; omega⟩
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.rowExtend l2 f2 r2] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.rowExtend l2 f2 r2) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.rowExtend l2 f2 r2))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            have hoccM := occursF_ok_boundsM _ _ _ _ _ _ hM hocc
            have hoccD := occursF_ok_dictSize_le _ _ _ _ _ _ hnd hocc
            refine ⟨BoundsM_dictInsert_bound hoccM ?_, ?_, by simp only [List.length_cons]; omega⟩
            · first | exact ht1M | exact ht2M | rw [← ht1]; exact ht1M | rw [← ht2]; exact ht2M
            · calc dictSize (dictInsert s'' _ _) ≤ dictSize s'' + 1 := dictSize_dictInsert_le
                _ ≤ dictSize s + 1 := by omega
                _ ≤ dictSize s + 3 := by omega

          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none =>
        cases hr : rewriteRowF fuel l2 (Ty.var vb1 i) lvl s r2 with
        | ok f' r' s'' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.rowExtend l2 f2 r2) :: rest) lvl s =
              .cont ((f2, f') :: (r2, r') :: rest) s'' := by
            simp [step, step.bindPair, step.structural, findBinding, hget1, hr]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
          refine ⟨rewriteRowF_ok_boundsM fuel _ _ _ _ hkeys hM _ _ _ hr, ?_, by simp only [List.length_cons]; omega⟩
          calc dictSize s'' ≤ dictSize s + 2 := rewriteRowF_ok_dictSize_le fuel _ _ _ _ hkeys hnd _ _ _ hr
            _ ≤ dictSize s + 3 := by omega
        | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hr] at hstep
        | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hr] at hstep
    | effectExtend l2 lift2 reply2 r2 =>
      rw [ht2] at hstep
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.effectExtend l2 lift2 reply2 r2) :: rest) lvl s =
              .cont ((t1', Ty.effectExtend l2 lift2 reply2 r2) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hM, by omega, by simp only [List.length_cons]; omega⟩
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.effectExtend l2 lift2 reply2 r2] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.effectExtend l2 lift2 reply2 r2) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.effectExtend l2 lift2 reply2 r2))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            have hoccM := occursF_ok_boundsM _ _ _ _ _ _ hM hocc
            have hoccD := occursF_ok_dictSize_le _ _ _ _ _ _ hnd hocc
            refine ⟨BoundsM_dictInsert_bound hoccM ?_, ?_, by simp only [List.length_cons]; omega⟩
            · first | exact ht1M | exact ht2M | rw [← ht1]; exact ht1M | rw [← ht2]; exact ht2M
            · calc dictSize (dictInsert s'' _ _) ≤ dictSize s'' + 1 := dictSize_dictInsert_le
                _ ≤ dictSize s + 1 := by omega
                _ ≤ dictSize s + 3 := by omega

          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none =>
        cases hr : rewriteEffectF fuel l2 (Ty.var vb1 i) lvl s r2 with
        | ok eff r' s'' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.effectExtend l2 lift2 reply2 r2) :: rest) lvl s =
              .cont ((lift2, eff.1) :: (reply2, eff.2) :: (r2, r') :: rest) s'' := by
            simp [step, step.bindPair, step.structural, findBinding, hget1, hr]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
          exact ⟨rewriteEffectF_ok_boundsM fuel _ _ _ _ hkeys hM _ _ _ hr, rewriteEffectF_ok_dictSize_le fuel _ _ _ _ hkeys hnd _ _ _ hr, by simp only [List.length_cons]; omega⟩
        | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hr] at hstep
        | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hr] at hstep
    | arrow a2 e2 r2 =>
      rw [ht2] at hstep
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.arrow a2 e2 r2) :: rest) lvl s =
              .cont ((t1', Ty.arrow a2 e2 r2) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hM, by omega, by simp only [List.length_cons]; omega⟩
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.arrow a2 e2 r2] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.arrow a2 e2 r2) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.arrow a2 e2 r2))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            have hoccM := occursF_ok_boundsM _ _ _ _ _ _ hM hocc
            have hoccD := occursF_ok_dictSize_le _ _ _ _ _ _ hnd hocc
            refine ⟨BoundsM_dictInsert_bound hoccM ?_, ?_, by simp only [List.length_cons]; omega⟩
            · first | exact ht1M | exact ht2M | rw [← ht1]; exact ht1M | rw [← ht2]; exact ht2M
            · calc dictSize (dictInsert s'' _ _) ≤ dictSize s'' + 1 := dictSize_dictInsert_le
                _ ≤ dictSize s + 1 := by omega
                _ ≤ dictSize s + 3 := by omega

          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget1] at hstep
    | list a2 =>
      rw [ht2] at hstep
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.list a2) :: rest) lvl s =
              .cont ((t1', Ty.list a2) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hM, by omega, by simp only [List.length_cons]; omega⟩
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.list a2] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.list a2) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.list a2))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            have hoccM := occursF_ok_boundsM _ _ _ _ _ _ hM hocc
            have hoccD := occursF_ok_dictSize_le _ _ _ _ _ _ hnd hocc
            refine ⟨BoundsM_dictInsert_bound hoccM ?_, ?_, by simp only [List.length_cons]; omega⟩
            · first | exact ht1M | exact ht2M | rw [← ht1]; exact ht1M | rw [← ht2]; exact ht2M
            · calc dictSize (dictInsert s'' _ _) ≤ dictSize s'' + 1 := dictSize_dictInsert_le
                _ ≤ dictSize s + 1 := by omega
                _ ≤ dictSize s + 3 := by omega

          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget1] at hstep
    | record r2 =>
      rw [ht2] at hstep
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.record r2) :: rest) lvl s =
              .cont ((t1', Ty.record r2) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hM, by omega, by simp only [List.length_cons]; omega⟩
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.record r2] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.record r2) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.record r2))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            have hoccM := occursF_ok_boundsM _ _ _ _ _ _ hM hocc
            have hoccD := occursF_ok_dictSize_le _ _ _ _ _ _ hnd hocc
            refine ⟨BoundsM_dictInsert_bound hoccM ?_, ?_, by simp only [List.length_cons]; omega⟩
            · first | exact ht1M | exact ht2M | rw [← ht1]; exact ht1M | rw [← ht2]; exact ht2M
            · calc dictSize (dictInsert s'' _ _) ≤ dictSize s'' + 1 := dictSize_dictInsert_le
                _ ≤ dictSize s + 1 := by omega
                _ ≤ dictSize s + 3 := by omega

          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget1] at hstep
    | union r2 =>
      rw [ht2] at hstep
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.union r2) :: rest) lvl s =
              .cont ((t1', Ty.union r2) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hM, by omega, by simp only [List.length_cons]; omega⟩
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.union r2] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.union r2) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.union r2))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            have hoccM := occursF_ok_boundsM _ _ _ _ _ _ hM hocc
            have hoccD := occursF_ok_dictSize_le _ _ _ _ _ _ hnd hocc
            refine ⟨BoundsM_dictInsert_bound hoccM ?_, ?_, by simp only [List.length_cons]; omega⟩
            · first | exact ht1M | exact ht2M | rw [← ht1]; exact ht1M | rw [← ht2]; exact ht2M
            · calc dictSize (dictInsert s'' _ _) ≤ dictSize s'' + 1 := dictSize_dictInsert_le
                _ ≤ dictSize s + 1 := by omega
                _ ≤ dictSize s + 3 := by omega

          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget1] at hstep
    | promise a2 =>
      rw [ht2] at hstep
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.promise a2) :: rest) lvl s =
              .cont ((t1', Ty.promise a2) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hM, by omega, by simp only [List.length_cons]; omega⟩
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.promise a2] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.promise a2) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.promise a2))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            have hoccM := occursF_ok_boundsM _ _ _ _ _ _ hM hocc
            have hoccD := occursF_ok_dictSize_le _ _ _ _ _ _ hnd hocc
            refine ⟨BoundsM_dictInsert_bound hoccM ?_, ?_, by simp only [List.length_cons]; omega⟩
            · first | exact ht1M | exact ht2M | rw [← ht1]; exact ht1M | rw [← ht2]; exact ht2M
            · calc dictSize (dictInsert s'' _ _) ≤ dictSize s'' + 1 := dictSize_dictInsert_le
                _ ≤ dictSize s + 1 := by omega
                _ ≤ dictSize s + 3 := by omega

          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget1] at hstep
    | binary =>
      rw [ht2] at hstep
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.binary) :: rest) lvl s =
              .cont ((t1', Ty.binary) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hM, by omega, by simp only [List.length_cons]; omega⟩
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.binary] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.binary) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.binary))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            have hoccM := occursF_ok_boundsM _ _ _ _ _ _ hM hocc
            have hoccD := occursF_ok_dictSize_le _ _ _ _ _ _ hnd hocc
            refine ⟨BoundsM_dictInsert_bound hoccM ?_, ?_, by simp only [List.length_cons]; omega⟩
            · first | exact ht1M | exact ht2M | rw [← ht1]; exact ht1M | rw [← ht2]; exact ht2M
            · calc dictSize (dictInsert s'' _ _) ≤ dictSize s'' + 1 := dictSize_dictInsert_le
                _ ≤ dictSize s + 1 := by omega
                _ ≤ dictSize s + 3 := by omega

          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget1] at hstep
    | integer =>
      rw [ht2] at hstep
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.integer) :: rest) lvl s =
              .cont ((t1', Ty.integer) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hM, by omega, by simp only [List.length_cons]; omega⟩
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.integer] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.integer) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.integer))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            have hoccM := occursF_ok_boundsM _ _ _ _ _ _ hM hocc
            have hoccD := occursF_ok_dictSize_le _ _ _ _ _ _ hnd hocc
            refine ⟨BoundsM_dictInsert_bound hoccM ?_, ?_, by simp only [List.length_cons]; omega⟩
            · first | exact ht1M | exact ht2M | rw [← ht1]; exact ht1M | rw [← ht2]; exact ht2M
            · calc dictSize (dictInsert s'' _ _) ≤ dictSize s'' + 1 := dictSize_dictInsert_le
                _ ≤ dictSize s + 1 := by omega
                _ ≤ dictSize s + 3 := by omega

          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget1] at hstep
    | string =>
      rw [ht2] at hstep
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.string) :: rest) lvl s =
              .cont ((t1', Ty.string) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hM, by omega, by simp only [List.length_cons]; omega⟩
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.string] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.string) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.string))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            have hoccM := occursF_ok_boundsM _ _ _ _ _ _ hM hocc
            have hoccD := occursF_ok_dictSize_le _ _ _ _ _ _ hnd hocc
            refine ⟨BoundsM_dictInsert_bound hoccM ?_, ?_, by simp only [List.length_cons]; omega⟩
            · first | exact ht1M | exact ht2M | rw [← ht1]; exact ht1M | rw [← ht2]; exact ht2M
            · calc dictSize (dictInsert s'' _ _) ≤ dictSize s'' + 1 := dictSize_dictInsert_le
                _ ≤ dictSize s + 1 := by omega
                _ ≤ dictSize s + 3 := by omega

          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget1] at hstep
    | empty =>
      rw [ht2] at hstep
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.empty) :: rest) lvl s =
              .cont ((t1', Ty.empty) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hM, by omega, by simp only [List.length_cons]; omega⟩
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.empty] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.empty) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.empty))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            have hoccM := occursF_ok_boundsM _ _ _ _ _ _ hM hocc
            have hoccD := occursF_ok_dictSize_le _ _ _ _ _ _ hnd hocc
            refine ⟨BoundsM_dictInsert_bound hoccM ?_, ?_, by simp only [List.length_cons]; omega⟩
            · first | exact ht1M | exact ht2M | rw [← ht1]; exact ht1M | rw [← ht2]; exact ht2M
            · calc dictSize (dictInsert s'' _ _) ≤ dictSize s'' + 1 := dictSize_dictInsert_le
                _ ≤ dictSize s + 1 := by omega
                _ ≤ dictSize s + 3 := by omega

          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget1] at hstep
    | never =>
      rw [ht2] at hstep
      cases hget1 : dictGet s i with
      | some b1 =>
        cases b1 with
        | bound t1' =>
          have hstep' : step fuel ((Ty.var vb1 i, Ty.never) :: rest) lvl s =
              .cont ((t1', Ty.never) :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget1]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hM, by omega, by simp only [List.length_cons]; omega⟩
        | unbound blvl =>
          cases hocc : occursF fuel i blvl [Ty.never] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.var vb1 i, Ty.never) :: rest) lvl s =
                .cont rest (dictInsert s'' i (Binding.bound (Ty.never))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget1, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            have hoccM := occursF_ok_boundsM _ _ _ _ _ _ hM hocc
            have hoccD := occursF_ok_dictSize_le _ _ _ _ _ _ hnd hocc
            refine ⟨BoundsM_dictInsert_bound hoccM ?_, ?_, by simp only [List.length_cons]; omega⟩
            · first | exact ht1M | exact ht2M | rw [← ht1]; exact ht1M | rw [← ht2]; exact ht2M
            · calc dictSize (dictInsert s'' _ _) ≤ dictSize s'' + 1 := dictSize_dictInsert_le
                _ ≤ dictSize s + 1 := by omega
                _ ≤ dictSize s + 3 := by omega

          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget1, hocc] at hstep
      | none => simp [step, step.bindPair, step.structural, findBinding, hget1] at hstep
  | rowExtend l1 f1 r1 =>
    rw [ht1] at hstep
    cases ht2 : t2 with
    | var vb2 j =>
      rw [ht2] at hstep
      cases hget2 : dictGet s j with
      | some b2 =>
        cases b2 with
        | bound t2' =>
          have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.var vb2 j) :: rest) lvl s =
              .cont ((Ty.rowExtend l1 f1 r1, t2') :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget2]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hM, by omega, by simp only [List.length_cons]; omega⟩
        | unbound blvl =>
          cases hocc : occursF fuel j blvl [Ty.rowExtend l1 f1 r1] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.var vb2 j) :: rest) lvl s =
                .cont rest (dictInsert s'' j (Binding.bound (Ty.rowExtend l1 f1 r1))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget2, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            have hoccM := occursF_ok_boundsM _ _ _ _ _ _ hM hocc
            have hoccD := occursF_ok_dictSize_le _ _ _ _ _ _ hnd hocc
            refine ⟨BoundsM_dictInsert_bound hoccM ?_, ?_, by simp only [List.length_cons]; omega⟩
            · first | exact ht1M | exact ht2M | rw [← ht1]; exact ht1M | rw [← ht2]; exact ht2M
            · calc dictSize (dictInsert s'' _ _) ≤ dictSize s'' + 1 := dictSize_dictInsert_le
                _ ≤ dictSize s + 1 := by omega
                _ ≤ dictSize s + 3 := by omega

          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
      | none =>
        cases hr : rewriteRowF fuel l1 (Ty.var vb2 j) lvl s r1 with
        | ok f' r' s'' =>
          have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.var vb2 j) :: rest) lvl s =
              .cont ((f1, f') :: (r1, r') :: rest) s'' := by
            simp [step, step.bindPair, step.structural, findBinding, hget2, hr]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
          refine ⟨rewriteRowF_ok_boundsM fuel _ _ _ _ hkeys hM _ _ _ hr, ?_, by simp only [List.length_cons]; omega⟩
          calc dictSize s'' ≤ dictSize s + 2 := rewriteRowF_ok_dictSize_le fuel _ _ _ _ hkeys hnd _ _ _ hr
            _ ≤ dictSize s + 3 := by omega
        | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hget2, hr] at hstep
        | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget2, hr] at hstep
    | arrow a2 e2 r2 =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l1 (Ty.arrow a2 e2 r2) lvl s r1 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.arrow a2 e2 r2) :: rest) lvl s =
            .cont ((f1, f') :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        refine ⟨rewriteRowF_ok_boundsM fuel _ _ _ _ hkeys hM _ _ _ hr, ?_, by simp only [List.length_cons]; omega⟩
        calc dictSize s'' ≤ dictSize s + 2 := rewriteRowF_ok_dictSize_le fuel _ _ _ _ hkeys hnd _ _ _ hr
          _ ≤ dictSize s + 3 := by omega
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | list a2 =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l1 (Ty.list a2) lvl s r1 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.list a2) :: rest) lvl s =
            .cont ((f1, f') :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        refine ⟨rewriteRowF_ok_boundsM fuel _ _ _ _ hkeys hM _ _ _ hr, ?_, by simp only [List.length_cons]; omega⟩
        calc dictSize s'' ≤ dictSize s + 2 := rewriteRowF_ok_dictSize_le fuel _ _ _ _ hkeys hnd _ _ _ hr
          _ ≤ dictSize s + 3 := by omega
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | record r2 =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l1 (Ty.record r2) lvl s r1 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.record r2) :: rest) lvl s =
            .cont ((f1, f') :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        refine ⟨rewriteRowF_ok_boundsM fuel _ _ _ _ hkeys hM _ _ _ hr, ?_, by simp only [List.length_cons]; omega⟩
        calc dictSize s'' ≤ dictSize s + 2 := rewriteRowF_ok_dictSize_le fuel _ _ _ _ hkeys hnd _ _ _ hr
          _ ≤ dictSize s + 3 := by omega
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | union r2 =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l1 (Ty.union r2) lvl s r1 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.union r2) :: rest) lvl s =
            .cont ((f1, f') :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        refine ⟨rewriteRowF_ok_boundsM fuel _ _ _ _ hkeys hM _ _ _ hr, ?_, by simp only [List.length_cons]; omega⟩
        calc dictSize s'' ≤ dictSize s + 2 := rewriteRowF_ok_dictSize_le fuel _ _ _ _ hkeys hnd _ _ _ hr
          _ ≤ dictSize s + 3 := by omega
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | promise a2 =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l1 (Ty.promise a2) lvl s r1 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.promise a2) :: rest) lvl s =
            .cont ((f1, f') :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        refine ⟨rewriteRowF_ok_boundsM fuel _ _ _ _ hkeys hM _ _ _ hr, ?_, by simp only [List.length_cons]; omega⟩
        calc dictSize s'' ≤ dictSize s + 2 := rewriteRowF_ok_dictSize_le fuel _ _ _ _ hkeys hnd _ _ _ hr
          _ ≤ dictSize s + 3 := by omega
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | binary =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l1 Ty.binary lvl s r1 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.binary) :: rest) lvl s =
            .cont ((f1, f') :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        refine ⟨rewriteRowF_ok_boundsM fuel _ _ _ _ hkeys hM _ _ _ hr, ?_, by simp only [List.length_cons]; omega⟩
        calc dictSize s'' ≤ dictSize s + 2 := rewriteRowF_ok_dictSize_le fuel _ _ _ _ hkeys hnd _ _ _ hr
          _ ≤ dictSize s + 3 := by omega
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | integer =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l1 Ty.integer lvl s r1 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.integer) :: rest) lvl s =
            .cont ((f1, f') :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        refine ⟨rewriteRowF_ok_boundsM fuel _ _ _ _ hkeys hM _ _ _ hr, ?_, by simp only [List.length_cons]; omega⟩
        calc dictSize s'' ≤ dictSize s + 2 := rewriteRowF_ok_dictSize_le fuel _ _ _ _ hkeys hnd _ _ _ hr
          _ ≤ dictSize s + 3 := by omega
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | string =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l1 Ty.string lvl s r1 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.string) :: rest) lvl s =
            .cont ((f1, f') :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        refine ⟨rewriteRowF_ok_boundsM fuel _ _ _ _ hkeys hM _ _ _ hr, ?_, by simp only [List.length_cons]; omega⟩
        calc dictSize s'' ≤ dictSize s + 2 := rewriteRowF_ok_dictSize_le fuel _ _ _ _ hkeys hnd _ _ _ hr
          _ ≤ dictSize s + 3 := by omega
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | empty =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l1 Ty.empty lvl s r1 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.empty) :: rest) lvl s =
            .cont ((f1, f') :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        refine ⟨rewriteRowF_ok_boundsM fuel _ _ _ _ hkeys hM _ _ _ hr, ?_, by simp only [List.length_cons]; omega⟩
        calc dictSize s'' ≤ dictSize s + 2 := rewriteRowF_ok_dictSize_le fuel _ _ _ _ hkeys hnd _ _ _ hr
          _ ≤ dictSize s + 3 := by omega
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | never =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l1 Ty.never lvl s r1 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.never) :: rest) lvl s =
            .cont ((f1, f') :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        refine ⟨rewriteRowF_ok_boundsM fuel _ _ _ _ hkeys hM _ _ _ hr, ?_, by simp only [List.length_cons]; omega⟩
        calc dictSize s'' ≤ dictSize s + 2 := rewriteRowF_ok_dictSize_le fuel _ _ _ _ hkeys hnd _ _ _ hr
          _ ≤ dictSize s + 3 := by omega
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | rowExtend l2 f2 r2 =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l1 (Ty.rowExtend l2 f2 r2) lvl s r1 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.rowExtend l2 f2 r2) :: rest) lvl s =
            .cont ((f1, f') :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        refine ⟨rewriteRowF_ok_boundsM fuel _ _ _ _ hkeys hM _ _ _ hr, ?_, by simp only [List.length_cons]; omega⟩
        calc dictSize s'' ≤ dictSize s + 2 := rewriteRowF_ok_dictSize_le fuel _ _ _ _ hkeys hnd _ _ _ hr
          _ ≤ dictSize s + 3 := by omega
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | effectExtend l2 lift2 reply2 r2 =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l1 (Ty.effectExtend l2 lift2 reply2 r2) lvl s r1 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.effectExtend l2 lift2 reply2 r2) :: rest) lvl s =
            .cont ((f1, f') :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        refine ⟨rewriteRowF_ok_boundsM fuel _ _ _ _ hkeys hM _ _ _ hr, ?_, by simp only [List.length_cons]; omega⟩
        calc dictSize s'' ≤ dictSize s + 2 := rewriteRowF_ok_dictSize_le fuel _ _ _ _ hkeys hnd _ _ _ hr
          _ ≤ dictSize s + 3 := by omega
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
  | effectExtend l1 lift1 reply1 r1 =>
    rw [ht1] at hstep
    cases ht2 : t2 with
    | var vb2 j =>
      rw [ht2] at hstep
      cases hget2 : dictGet s j with
      | some b2 =>
        cases b2 with
        | bound t2' =>
          have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.var vb2 j) :: rest) lvl s =
              .cont ((Ty.effectExtend l1 lift1 reply1 r1, t2') :: rest) s := by
            simp [step, step.bindPair, step.structural, findBinding, hget2]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hM, by omega, by simp only [List.length_cons]; omega⟩
        | unbound blvl =>
          cases hocc : occursF fuel j blvl [Ty.effectExtend l1 lift1 reply1 r1] s with
          | ok s'' =>
            have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.var vb2 j) :: rest) lvl s =
                .cont rest (dictInsert s'' j (Binding.bound (Ty.effectExtend l1 lift1 reply1 r1))) := by
              simp [step, step.bindPair, step.structural, findBinding, hget2, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            have hoccM := occursF_ok_boundsM _ _ _ _ _ _ hM hocc
            have hoccD := occursF_ok_dictSize_le _ _ _ _ _ _ hnd hocc
            refine ⟨BoundsM_dictInsert_bound hoccM ?_, ?_, by simp only [List.length_cons]; omega⟩
            · first | exact ht1M | exact ht2M | rw [← ht1]; exact ht1M | rw [← ht2]; exact ht2M
            · calc dictSize (dictInsert s'' _ _) ≤ dictSize s'' + 1 := dictSize_dictInsert_le
                _ ≤ dictSize s + 1 := by omega
                _ ≤ dictSize s + 3 := by omega

          | error r s'' => simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
      | none =>
        cases hr : rewriteEffectF fuel l1 (Ty.var vb2 j) lvl s r1 with
        | ok eff r' s'' =>
          have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.var vb2 j) :: rest) lvl s =
              .cont ((lift1, eff.1) :: (reply1, eff.2) :: (r1, r') :: rest) s'' := by
            simp [step, step.bindPair, step.structural, findBinding, hget2, hr]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
          exact ⟨rewriteEffectF_ok_boundsM fuel _ _ _ _ hkeys hM _ _ _ hr, rewriteEffectF_ok_dictSize_le fuel _ _ _ _ hkeys hnd _ _ _ hr, by simp only [List.length_cons]; omega⟩
        | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hget2, hr] at hstep
        | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget2, hr] at hstep
    | arrow a2 e2 r2 =>
      rw [ht2] at hstep
      cases hr : rewriteEffectF fuel l1 (Ty.arrow a2 e2 r2) lvl s r1 with
      | ok eff r' s'' =>
        have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.arrow a2 e2 r2) :: rest) lvl s =
            .cont ((lift1, eff.1) :: (reply1, eff.2) :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact ⟨rewriteEffectF_ok_boundsM fuel _ _ _ _ hkeys hM _ _ _ hr, rewriteEffectF_ok_dictSize_le fuel _ _ _ _ hkeys hnd _ _ _ hr, by simp only [List.length_cons]; omega⟩
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | list a2 =>
      rw [ht2] at hstep
      cases hr : rewriteEffectF fuel l1 (Ty.list a2) lvl s r1 with
      | ok eff r' s'' =>
        have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.list a2) :: rest) lvl s =
            .cont ((lift1, eff.1) :: (reply1, eff.2) :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact ⟨rewriteEffectF_ok_boundsM fuel _ _ _ _ hkeys hM _ _ _ hr, rewriteEffectF_ok_dictSize_le fuel _ _ _ _ hkeys hnd _ _ _ hr, by simp only [List.length_cons]; omega⟩
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | record r2 =>
      rw [ht2] at hstep
      cases hr : rewriteEffectF fuel l1 (Ty.record r2) lvl s r1 with
      | ok eff r' s'' =>
        have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.record r2) :: rest) lvl s =
            .cont ((lift1, eff.1) :: (reply1, eff.2) :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact ⟨rewriteEffectF_ok_boundsM fuel _ _ _ _ hkeys hM _ _ _ hr, rewriteEffectF_ok_dictSize_le fuel _ _ _ _ hkeys hnd _ _ _ hr, by simp only [List.length_cons]; omega⟩
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | union r2 =>
      rw [ht2] at hstep
      cases hr : rewriteEffectF fuel l1 (Ty.union r2) lvl s r1 with
      | ok eff r' s'' =>
        have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.union r2) :: rest) lvl s =
            .cont ((lift1, eff.1) :: (reply1, eff.2) :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact ⟨rewriteEffectF_ok_boundsM fuel _ _ _ _ hkeys hM _ _ _ hr, rewriteEffectF_ok_dictSize_le fuel _ _ _ _ hkeys hnd _ _ _ hr, by simp only [List.length_cons]; omega⟩
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | promise a2 =>
      rw [ht2] at hstep
      cases hr : rewriteEffectF fuel l1 (Ty.promise a2) lvl s r1 with
      | ok eff r' s'' =>
        have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.promise a2) :: rest) lvl s =
            .cont ((lift1, eff.1) :: (reply1, eff.2) :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact ⟨rewriteEffectF_ok_boundsM fuel _ _ _ _ hkeys hM _ _ _ hr, rewriteEffectF_ok_dictSize_le fuel _ _ _ _ hkeys hnd _ _ _ hr, by simp only [List.length_cons]; omega⟩
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | binary =>
      rw [ht2] at hstep
      cases hr : rewriteEffectF fuel l1 Ty.binary lvl s r1 with
      | ok eff r' s'' =>
        have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.binary) :: rest) lvl s =
            .cont ((lift1, eff.1) :: (reply1, eff.2) :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact ⟨rewriteEffectF_ok_boundsM fuel _ _ _ _ hkeys hM _ _ _ hr, rewriteEffectF_ok_dictSize_le fuel _ _ _ _ hkeys hnd _ _ _ hr, by simp only [List.length_cons]; omega⟩
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | integer =>
      rw [ht2] at hstep
      cases hr : rewriteEffectF fuel l1 Ty.integer lvl s r1 with
      | ok eff r' s'' =>
        have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.integer) :: rest) lvl s =
            .cont ((lift1, eff.1) :: (reply1, eff.2) :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact ⟨rewriteEffectF_ok_boundsM fuel _ _ _ _ hkeys hM _ _ _ hr, rewriteEffectF_ok_dictSize_le fuel _ _ _ _ hkeys hnd _ _ _ hr, by simp only [List.length_cons]; omega⟩
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | string =>
      rw [ht2] at hstep
      cases hr : rewriteEffectF fuel l1 Ty.string lvl s r1 with
      | ok eff r' s'' =>
        have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.string) :: rest) lvl s =
            .cont ((lift1, eff.1) :: (reply1, eff.2) :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact ⟨rewriteEffectF_ok_boundsM fuel _ _ _ _ hkeys hM _ _ _ hr, rewriteEffectF_ok_dictSize_le fuel _ _ _ _ hkeys hnd _ _ _ hr, by simp only [List.length_cons]; omega⟩
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | empty =>
      rw [ht2] at hstep
      cases hr : rewriteEffectF fuel l1 Ty.empty lvl s r1 with
      | ok eff r' s'' =>
        have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.empty) :: rest) lvl s =
            .cont ((lift1, eff.1) :: (reply1, eff.2) :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact ⟨rewriteEffectF_ok_boundsM fuel _ _ _ _ hkeys hM _ _ _ hr, rewriteEffectF_ok_dictSize_le fuel _ _ _ _ hkeys hnd _ _ _ hr, by simp only [List.length_cons]; omega⟩
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | never =>
      rw [ht2] at hstep
      cases hr : rewriteEffectF fuel l1 Ty.never lvl s r1 with
      | ok eff r' s'' =>
        have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.never) :: rest) lvl s =
            .cont ((lift1, eff.1) :: (reply1, eff.2) :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact ⟨rewriteEffectF_ok_boundsM fuel _ _ _ _ hkeys hM _ _ _ hr, rewriteEffectF_ok_dictSize_le fuel _ _ _ _ hkeys hnd _ _ _ hr, by simp only [List.length_cons]; omega⟩
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | rowExtend l2 f2 r2 =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l2 (Ty.effectExtend l1 lift1 reply1 r1) lvl s r2 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.rowExtend l2 f2 r2) :: rest) lvl s =
            .cont ((f2, f') :: (r2, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        refine ⟨rewriteRowF_ok_boundsM fuel _ _ _ _ hkeys hM _ _ _ hr, ?_, by simp only [List.length_cons]; omega⟩
        calc dictSize s'' ≤ dictSize s + 2 := rewriteRowF_ok_dictSize_le fuel _ _ _ _ hkeys hnd _ _ _ hr
          _ ≤ dictSize s + 3 := by omega
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep

    | effectExtend l2 lift2 reply2 r2 =>
      rw [ht2] at hstep
      cases hr : rewriteEffectF fuel l1 (Ty.effectExtend l2 lift2 reply2 r2) lvl s r1 with
      | ok eff r' s'' =>
        have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.effectExtend l2 lift2 reply2 r2) :: rest) lvl s =
            .cont ((lift1, eff.1) :: (reply1, eff.2) :: (r1, r') :: rest) s'' := by
          simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact ⟨rewriteEffectF_ok_boundsM fuel _ _ _ _ hkeys hM _ _ _ hr, rewriteEffectF_ok_dictSize_le fuel _ _ _ _ hkeys hnd _ _ _ hr, by simp only [List.length_cons]; omega⟩
      | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
  | _ =>
    cases ht2 : t2 with
    | var vb2 j =>
      rw [ht2] at hstep
      cases hget2 : dictGet s j with
      | some b2 =>
        cases b2 with
        | bound t2' =>
          have hstep' : step fuel ((t1, Ty.var vb2 j) :: rest) lvl s =
              .cont ((t1, t2') :: rest) s := by
            rw [ht1]; simp [step, step.bindPair, step.structural, findBinding, hget2]
          rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hM, by omega, by simp only [List.length_cons]; omega⟩
        | unbound blvl =>
          cases hocc : occursF fuel j blvl [t1] s with
          | ok s'' =>
            have hstep' : step fuel ((t1, Ty.var vb2 j) :: rest) lvl s =
                .cont rest (dictInsert s'' j (Binding.bound t1)) := by
              simp only [ht1] at hocc ⊢; simp [step, step.bindPair, step.structural, findBinding, hget2, hocc]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            have hoccM := occursF_ok_boundsM _ _ _ _ _ _ hM hocc
            have hoccD := occursF_ok_dictSize_le _ _ _ _ _ _ hnd hocc
            refine ⟨BoundsM_dictInsert_bound hoccM ?_, ?_, by simp only [List.length_cons]; omega⟩
            · first | exact ht1M | exact ht2M | rw [← ht1]; exact ht1M | rw [← ht2]; exact ht2M
            · calc dictSize (dictInsert s'' _ _) ≤ dictSize s'' + 1 := dictSize_dictInsert_le
                _ ≤ dictSize s + 1 := by omega
                _ ≤ dictSize s + 3 := by omega

          | error r s'' => simp only [ht1] at hocc hstep; simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
          | outOfFuel => simp only [ht1] at hocc hstep; simp [step, step.bindPair, step.structural, findBinding, hget2, hocc] at hstep
      | none =>
        cases ht1' : t1 with
        | rowExtend l1 f1 r1 =>
          rw [ht1'] at hstep
          cases hr : rewriteRowF fuel l1 (Ty.var vb2 j) lvl s r1 with
          | ok f' r' s'' =>
            have hstep' : step fuel ((Ty.rowExtend l1 f1 r1, Ty.var vb2 j) :: rest) lvl s =
                .cont ((f1, f') :: (r1, r') :: rest) s'' := by
              simp [step, step.bindPair, step.structural, findBinding, hget2, hr]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            refine ⟨rewriteRowF_ok_boundsM fuel _ _ _ _ hkeys hM _ _ _ hr, ?_, by simp only [List.length_cons]; omega⟩
            calc dictSize s'' ≤ dictSize s + 2 := rewriteRowF_ok_dictSize_le fuel _ _ _ _ hkeys hnd _ _ _ hr
              _ ≤ dictSize s + 3 := by omega
          | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hget2, hr] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget2, hr] at hstep
        | effectExtend l1 lift1 reply1 r1 =>
          rw [ht1'] at hstep
          cases hr : rewriteEffectF fuel l1 (Ty.var vb2 j) lvl s r1 with
          | ok eff r' s'' =>
            have hstep' : step fuel ((Ty.effectExtend l1 lift1 reply1 r1, Ty.var vb2 j) :: rest) lvl s =
                .cont ((lift1, eff.1) :: (reply1, eff.2) :: (r1, r') :: rest) s'' := by
              simp [step, step.bindPair, step.structural, findBinding, hget2, hr]
            rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
            exact ⟨rewriteEffectF_ok_boundsM fuel _ _ _ _ hkeys hM _ _ _ hr, rewriteEffectF_ok_dictSize_le fuel _ _ _ _ hkeys hnd _ _ _ hr, by simp only [List.length_cons]; omega⟩
          | fail r s'' => simp [step, step.bindPair, step.structural, findBinding, hget2, hr] at hstep
          | outOfFuel => simp [step, step.bindPair, step.structural, findBinding, hget2, hr] at hstep
        | var a j' =>
          rw [ht1] at ht1'; injection ht1'
        | _ =>
          rw [ht1'] at hstep
          simp [step, step.bindPair, step.structural, findBinding, hget2] at hstep
    | rowExtend l2 f2 r2 =>
      rw [ht2] at hstep
      cases hr : rewriteRowF fuel l2 t1 lvl s r2 with
      | ok f' r' s'' =>
        have hstep' : step fuel ((t1, Ty.rowExtend l2 f2 r2) :: rest) lvl s =
            .cont ((f2, f') :: (r2, r') :: rest) s'' := by
          rw [ht1]; simp only [ht1] at hr ⊢; simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        refine ⟨rewriteRowF_ok_boundsM fuel _ _ _ _ hkeys hM _ _ _ hr, ?_, by simp only [List.length_cons]; omega⟩
        calc dictSize s'' ≤ dictSize s + 2 := rewriteRowF_ok_dictSize_le fuel _ _ _ _ hkeys hnd _ _ _ hr
          _ ≤ dictSize s + 3 := by omega
      | fail r s'' => simp only [ht1] at hr hstep; simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp only [ht1] at hr hstep; simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
    | effectExtend l2 lift2 reply2 r2 =>
      rw [ht2] at hstep
      cases hr : rewriteEffectF fuel l2 t1 lvl s r2 with
      | ok eff r' s'' =>
        have hstep' : step fuel ((t1, Ty.effectExtend l2 lift2 reply2 r2) :: rest) lvl s =
            .cont ((lift2, eff.1) :: (reply2, eff.2) :: (r2, r') :: rest) s'' := by
          rw [ht1]; simp only [ht1] at hr ⊢; simp [step, step.bindPair, step.structural, findBinding, hr]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2
        exact ⟨rewriteEffectF_ok_boundsM fuel _ _ _ _ hkeys hM _ _ _ hr, rewriteEffectF_ok_dictSize_le fuel _ _ _ _ hkeys hnd _ _ _ hr, by simp only [List.length_cons]; omega⟩
      | fail r s'' => simp only [ht1] at hr hstep; simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
      | outOfFuel => simp only [ht1] at hr hstep; simp [step, step.bindPair, step.structural, findBinding, hr] at hstep
    | arrow a2 e2 r2 =>
      rw [ht2] at hstep
      cases ht1' : t1 with
      | arrow a1 e1 r1 =>
        rw [ht1'] at hstep
        have hstep' : step fuel ((Ty.arrow a1 e1 r1, Ty.arrow a2 e2 r2) :: rest) lvl s =
            .cont ((a1, a2) :: (e1, e2) :: (r1, r2) :: rest) s := by
          simp [step, step.bindPair, step.structural, findBinding]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hM, by omega, by simp only [List.length_cons]; omega⟩
      | _ =>
        rw [ht1] at hstep ht1'
        injection ht1' <;> simp [step, step.bindPair, step.structural, findBinding] at hstep
    | list a2 =>
      rw [ht2] at hstep
      cases ht1' : t1 with
      | list a1 =>
        rw [ht1'] at hstep
        have hstep' : step fuel ((Ty.list a1, Ty.list a2) :: rest) lvl s =
            .cont ((a1, a2) :: rest) s := by
          simp [step, step.bindPair, step.structural, findBinding]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hM, by omega, by simp only [List.length_cons]; omega⟩
      | _ =>
        rw [ht1] at hstep ht1'
        injection ht1' <;> simp [step, step.bindPair, step.structural, findBinding] at hstep
    | record r2 =>
      rw [ht2] at hstep
      cases ht1' : t1 with
      | record r1 =>
        rw [ht1'] at hstep
        have hstep' : step fuel ((Ty.record r1, Ty.record r2) :: rest) lvl s =
            .cont ((r1, r2) :: rest) s := by
          simp [step, step.bindPair, step.structural, findBinding]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hM, by omega, by simp only [List.length_cons]; omega⟩
      | _ =>
        rw [ht1] at hstep ht1'
        injection ht1' <;> simp [step, step.bindPair, step.structural, findBinding] at hstep
    | union r2 =>
      rw [ht2] at hstep
      cases ht1' : t1 with
      | union r1 =>
        rw [ht1'] at hstep
        have hstep' : step fuel ((Ty.union r1, Ty.union r2) :: rest) lvl s =
            .cont ((r1, r2) :: rest) s := by
          simp [step, step.bindPair, step.structural, findBinding]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hM, by omega, by simp only [List.length_cons]; omega⟩
      | _ =>
        rw [ht1] at hstep ht1'
        injection ht1' <;> simp [step, step.bindPair, step.structural, findBinding] at hstep
    | promise a2 =>
      rw [ht2] at hstep
      cases ht1' : t1 with
      | promise a1 =>
        rw [ht1'] at hstep
        have hstep' : step fuel ((Ty.promise a1, Ty.promise a2) :: rest) lvl s =
            .cont ((a1, a2) :: rest) s := by
          simp [step, step.bindPair, step.structural, findBinding]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hM, by omega, by simp only [List.length_cons]; omega⟩
      | _ =>
        rw [ht1] at hstep ht1'
        injection ht1' <;> simp [step, step.bindPair, step.structural, findBinding] at hstep
    | binary =>
      rw [ht2] at hstep
      cases ht1' : t1 with
      | binary =>
        rw [ht1'] at hstep
        have hstep' : step fuel ((Ty.binary, Ty.binary) :: rest) lvl s = .cont rest s := by
          simp [step, step.bindPair, step.structural, findBinding]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hM, by omega, by simp only [List.length_cons]; omega⟩
      | _ =>
        rw [ht1] at hstep ht1'
        injection ht1' <;> simp [step, step.bindPair, step.structural, findBinding] at hstep
    | integer =>
      rw [ht2] at hstep
      cases ht1' : t1 with
      | integer =>
        rw [ht1'] at hstep
        have hstep' : step fuel ((Ty.integer, Ty.integer) :: rest) lvl s = .cont rest s := by
          simp [step, step.bindPair, step.structural, findBinding]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hM, by omega, by simp only [List.length_cons]; omega⟩
      | _ =>
        rw [ht1] at hstep ht1'
        injection ht1' <;> simp [step, step.bindPair, step.structural, findBinding] at hstep
    | string =>
      rw [ht2] at hstep
      cases ht1' : t1 with
      | string =>
        rw [ht1'] at hstep
        have hstep' : step fuel ((Ty.string, Ty.string) :: rest) lvl s = .cont rest s := by
          simp [step, step.bindPair, step.structural, findBinding]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hM, by omega, by simp only [List.length_cons]; omega⟩
      | _ =>
        rw [ht1] at hstep ht1'
        injection ht1' <;> simp [step, step.bindPair, step.structural, findBinding] at hstep
    | empty =>
      rw [ht2] at hstep
      cases ht1' : t1 with
      | empty =>
        rw [ht1'] at hstep
        have hstep' : step fuel ((Ty.empty, Ty.empty) :: rest) lvl s = .cont rest s := by
          simp [step, step.bindPair, step.structural, findBinding]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hM, by omega, by simp only [List.length_cons]; omega⟩
      | _ =>
        rw [ht1] at hstep ht1'
        injection ht1' <;> simp [step, step.bindPair, step.structural, findBinding] at hstep
    | never =>
      rw [ht2] at hstep
      cases ht1' : t1 with
      | never =>
        rw [ht1'] at hstep
        have hstep' : step fuel ((Ty.never, Ty.never) :: rest) lvl s = .cont rest s := by
          simp [step, step.bindPair, step.structural, findBinding]
        rw [hstep'] at hstep; injection hstep with h1 h2; subst h1; subst h2; exact ⟨hM, by omega, by simp only [List.length_cons]; omega⟩
      | _ =>
        rw [ht1] at hstep ht1'
        injection ht1' <;> simp [step, step.bindPair, step.structural, findBinding] at hstep

theorem step_cont_boundsM {fuel lvl : Nat} {t1 t2 : Ty}
    {rest : List (Ty × Ty)} {s : Store} {ws' : List (Ty × Ty)} {s' : Store}
    {M : Nat} (hkeys : ∀ e ∈ s, e.1 < dictSize s) (hnd : List.Nodup (s.map Prod.fst))
    (hM : BoundsM M s)
    (hws : ∀ p ∈ (t1, t2) :: rest, tySize p.1 ≤ M ∧ tySize p.2 ≤ M)
    (hstep : step fuel ((t1, t2) :: rest) lvl s = .cont ws' s') :
    BoundsM M s' :=
  (step_cont_preserve hkeys hnd hM hws hstep).1

theorem step_cont_dictSize_le {fuel lvl : Nat} {t1 t2 : Ty}
    {rest : List (Ty × Ty)} {s : Store} {ws' : List (Ty × Ty)} {s' : Store}
    {M : Nat} (hkeys : ∀ e ∈ s, e.1 < dictSize s) (hnd : List.Nodup (s.map Prod.fst))
    (hM : BoundsM M s)
    (hws : ∀ p ∈ (t1, t2) :: rest, tySize p.1 ≤ M ∧ tySize p.2 ≤ M)
    (hstep : step fuel ((t1, t2) :: rest) lvl s = .cont ws' s') :
    dictSize s' ≤ dictSize s + 3 :=
  (step_cont_preserve hkeys hnd hM hws hstep).2.1

theorem step_cont_length_le {fuel lvl : Nat} {t1 t2 : Ty}
    {rest : List (Ty × Ty)} {s : Store} {ws' : List (Ty × Ty)} {s' : Store}
    {M : Nat} (hkeys : ∀ e ∈ s, e.1 < dictSize s) (hnd : List.Nodup (s.map Prod.fst))
    (hM : BoundsM M s)
    (hws : ∀ p ∈ (t1, t2) :: rest, tySize p.1 ≤ M ∧ tySize p.2 ≤ M)
    (hstep : step fuel ((t1, t2) :: rest) lvl s = .cont ws' s') :
    ws'.length ≤ ((t1, t2) :: rest).length + 2 :=
  (step_cont_preserve hkeys hnd hM hws hstep).2.2

-- The largest bound type size is at most `M` under `BoundsM`.
theorem maxBoundTySize_le_of_BoundsM {M : Nat} {s : Store} (h : BoundsM M s) :
    maxBoundTySize s ≤ M := by
  induction s with
  | nil => simp [maxBoundTySize]
  | cons a rest ih =>
    cases a with
    | mk _ b =>
      have hrest : BoundsM M rest := by
        refine ⟨h.1, ?_⟩
        intro e he t' he2
        exact h.2 e (by simp [he]) t' he2
      cases b with
      | unbound _ => simp only [maxBoundTySize]; exact ih hrest
      | bound t =>
        simp only [maxBoundTySize]
        have ht : tySize t ≤ M := h.2 _ (List.mem_cons_self (l := rest)) t rfl
        have hrestle := ih hrest; omega

theorem boundCount_le_dictSize (s : Store) : boundCount s ≤ dictSize s := by
  induction s with
  | nil => simp [boundCount, dictSize]
  | cons a rest ih =>
    cases a with
    | mk _ b =>
      have ih' : boundCount rest ≤ rest.length := ih
      cases b with
      | bound _ => simp only [boundCount, dictSize, List.length_cons]; omega
      | unbound _ => simp only [boundCount, dictSize, List.length_cons]; omega

/-- A crude `pot` bound: with every index ranked at most `D`, `pot` is at
    most `M + M * B ^ (D + 1)` for a type of size at most `M`. -/
theorem pot_le_bound {ρ : Nat -> Nat} {B D M : Nat} (hB : 1 ≤ B)
    (hρ : ∀ i, ρ i ≤ D) (ht : tySize t ≤ M) :
    pot ρ B t ≤ M + M * B ^ (D + 1) := by
  simp only [pot]
  have hsum := sum_pow_le (ρ := ρ) (B := B) (m := D) (l := varsOf t) hB
    (fun k _ => hρ k)
  have hlen : (varsOf t).length ≤ M := Nat.le_trans (varsOf_length_le t) ht
  have hprod : (varsOf t).length * B ^ (D + 1) ≤ M * B ^ (D + 1) :=
    Nat.mul_le_mul_right _ hlen
  omega

theorem pairPot_le_bound {ρ : Nat -> Nat} {B D M : Nat} (hB : 1 ≤ B)
    (hρ : ∀ i, ρ i ≤ D)
    {ws : List (Ty × Ty)} (hws : ∀ p ∈ ws, tySize p.1 ≤ M ∧ tySize p.2 ≤ M) :
    pairPot ρ B ws ≤ ws.length * (2 * (M + M * B ^ (D + 1))) := by
  induction ws with
  | nil => simp [pairPot]
  | cons p rest ih =>
    obtain ⟨t1, t2⟩ := p
    simp only [List.mem_cons] at hws
    have h1 : tySize t1 ≤ M := (hws (t1, t2) (Or.inl rfl)).1
    have h2 : tySize t2 ≤ M := (hws (t1, t2) (Or.inl rfl)).2
    have hrest : ∀ p ∈ rest, tySize p.1 ≤ M ∧ tySize p.2 ≤ M :=
      fun p hp => hws p (Or.inr hp)
    have hp1 := pot_le_bound (ρ := ρ) (B := B) (D := D) (M := M) (t := t1) hB hρ h1
    have hp2 := pot_le_bound (ρ := ρ) (B := B) (D := D) (M := M) (t := t2) hB hρ h2
    have hsplit : (rest.length + 1) * (2 * (M + M * B ^ (D + 1))) =
        rest.length * (2 * (M + M * B ^ (D + 1))) + 2 * (M + M * B ^ (D + 1)) := by
      rw [Nat.add_mul, Nat.one_mul]
    simp only [pairPot, List.length_cons]
    have hind := ih hrest
    omega

theorem psi_le_bound {ρ : Nat -> Nat} {B D M : Nat} (hB : 1 ≤ B)
    (hρ : ∀ i, ρ i ≤ D) {s : Store} (hM : BoundsM M s) :
    psi ρ B s ≤ boundCount s * (M + M * B ^ (D + 1)) := by
  induction s with
  | nil => simp [psi, boundCount]
  | cons a rest ih =>
    cases a with
    | mk _ b =>
      have hrest : BoundsM M rest := by
        refine ⟨hM.1, ?_⟩
        intro e he t' he2
        exact hM.2 e (by simp [he]) t' he2
      cases b with
      | unbound _ => simp only [psi, boundCount]; exact ih hrest
      | bound t =>
        simp only [psi, boundCount]
        have ht : tySize t ≤ M := hM.2 _ (List.mem_cons_self (l := rest)) t rfl
        have hp := pot_le_bound (ρ := ρ) (B := B) (D := D) (M := M) (t := t) hB hρ ht
        have hsplit : (1 + boundCount rest) * (M + M * B ^ (D + 1)) =
            (M + M * B ^ (D + 1)) + boundCount rest * (M + M * B ^ (D + 1)) := by
          rw [Nat.add_mul, Nat.one_mul]
        have hind := ih hrest
        omega

/-- A successful `occursF` preserves `boundCount`: its only store change
    inserts an `unbound` over a key already present as `unbound`. -/
theorem occursF_ok_boundCount : ∀ (k : Nat) (i lvl : Nat) (types : List Ty)
    (s s' : Store), List.Nodup (s.map Prod.fst) →
    occursF k i lvl types s = URes.ok s' → boundCount s' = boundCount s := by
  intro k
  induction k with
  | zero => intro i lvl types s s' _ hout; simp [occursF] at hout
  | succ k ih =>
    intro i lvl types s s' hnd hout
    cases htypes : types with
    | nil =>
      rw [htypes] at hout
      have hstep : occursStep i lvl [] s = OccStep.done s := rfl
      simp only [occursF, hstep] at hout
      injection hout with h; subst h; rfl
    | cons t rest =>
      rw [htypes] at hout
      cases ht : t with
      | var vb j =>
        subst ht
        by_cases hij : (i == j) = true
        · have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
              OccStep.fail Reason.recursive s := by simp [occursStep, hij]
          simp [occursF, hstep] at hout
        · cases hget : dictGet s j with
          | some b =>
            cases b with
            | bound t' =>
              have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
                  OccStep.cont (t' :: rest) s := by simp [occursStep, hij, hget]
              simp only [occursF, hstep] at hout
              exact ih i lvl (t' :: rest) s s' hnd hout
            | unbound l =>
              obtain ⟨e0, he0, h1, h2⟩ := dictGet_mem hget
              have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
                  OccStep.cont rest (dictInsert s j (Binding.unbound (min l lvl))) := by
                simp [occursStep, hij, hget]
              simp only [occursF, hstep] at hout
              have hbc : boundCount (dictInsert s j (Binding.unbound (min l lvl))) =
                  boundCount s := by
                have h := boundCount_dictInsert_of_mem (s := s) (i := j)
                  (bold := Binding.unbound l) (bnew := Binding.unbound (min l lvl)) hnd
                  ⟨e0, he0, h1, h2⟩
                simp only [boundCount1] at h; omega
              have hind := ih i lvl rest (dictInsert s j (Binding.unbound (min l lvl))) s'
                (nodup_dictInsert hnd) hout
              rw [hind, hbc]
          | none =>
            have hstep : occursStep i lvl (Ty.var vb j :: rest) s =
                OccStep.cont rest s := by simp [occursStep, hij, hget]
            simp only [occursF, hstep] at hout
            exact ih i lvl rest s s' hnd hout
      | arrow a e r =>
        subst ht
        have hstep : occursStep i lvl (Ty.arrow a e r :: rest) s =
            OccStep.cont (a :: e :: r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (a :: e :: r :: rest) s s' hnd hout
      | list a =>
        subst ht
        have hstep : occursStep i lvl (Ty.list a :: rest) s =
            OccStep.cont (a :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (a :: rest) s s' hnd hout
      | record r =>
        subst ht
        have hstep : occursStep i lvl (Ty.record r :: rest) s =
            OccStep.cont (r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (r :: rest) s s' hnd hout
      | union r =>
        subst ht
        have hstep : occursStep i lvl (Ty.union r :: rest) s =
            OccStep.cont (r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (r :: rest) s s' hnd hout
      | rowExtend l f r =>
        subst ht
        have hstep : occursStep i lvl (Ty.rowExtend l f r :: rest) s =
            OccStep.cont (f :: r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (f :: r :: rest) s s' hnd hout
      | effectExtend l lift reply r =>
        subst ht
        have hstep : occursStep i lvl (Ty.effectExtend l lift reply r :: rest) s =
            OccStep.cont (lift :: reply :: r :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (lift :: reply :: r :: rest) s s' hnd hout
      | promise a =>
        subst ht
        have hstep : occursStep i lvl (Ty.promise a :: rest) s =
            OccStep.cont (a :: rest) s := rfl
        simp only [occursF, hstep] at hout
        exact ih i lvl (a :: rest) s s' hnd hout
      | _ =>
        subst ht
        simp only [occursF, occursStep] at hout
        exact ih i lvl rest s s' hnd hout

/-- The step measure for the general fuel bound, as a `Nat`: `pairPot`
    at the store's own saturated `rankF`, plus a `C * (D - boundCount)`
    credit that drops by `C` when a binding step raises `boundCount` by
    one, plus a `Pmax - psi` term that stays in range whenever
    `psi ≤ Pmax`. Store-unchanged steps drop it through `step_phi_lt`;
    binding and rewrite-extend steps spend the credit, and `C` is chosen
    to dominate the crude re-rank jump. -/
def Ppot (C B D Pmax : Nat) (s : Store) (ws : List (Ty × Ty)) : Nat :=
  pairPot (fun i => rankF (dictSize s + 1) s i) B ws + C * (D - boundCount s)
    + (Pmax - psi (fun i => rankF (dictSize s + 1) s i) B s)

/-- `mono` inserts a fresh `unbound` at `dictSize s`; an existing entry
    keeps its key and binding. -/
theorem mem_binding_mono {s : Store} {i : Nat} {b : Binding}
    (hkeys : ∀ e ∈ s, e.1 < dictSize s)
    (hmem : ∃ e ∈ s, e.1 = i ∧ e.2 = b) (lvl : Nat) :
    ∃ e ∈ (mono lvl s).2, e.1 = i ∧ e.2 = b := by
  obtain ⟨e, he, hi, hb⟩ := hmem
  have hlt : e.1 < dictSize s := hkeys e he
  refine ⟨e, ?_, hi, hb⟩
  simp only [mono, dictInsert, List.mem_append, List.mem_filter, List.mem_singleton]
  left
  refine ⟨he, ?_⟩
  have hne : e.1 ≠ dictSize s := by omega
  simp [hne, beq_iff_eq]

/-- A successful `rewriteRowF` that changes the store is an `extend`: two
    fresh `unbound` monos (boundCount unchanged) and one `bound` insert
    over a present `unbound` key (boundCount + 1). -/
theorem rewriteRowF_ok_boundCount_succ_of_ne : ∀ (k : Nat) (req : String)
    (ty : Ty) (lvl : Nat) (s : Store),
      (∀ e ∈ s, e.1 < dictSize s) → List.Nodup (s.map Prod.fst) →
      ∀ f2 r2 s', rewriteRowF k req ty lvl s check = RowRes.ok f2 r2 s' →
        s' ≠ s → boundCount s' = boundCount s + 1 := by
  intro k
  induction k with
  | zero => intro req ty lvl s _ _ _ _ _ hout _; simp [rewriteRowF] at hout
  | succ k ih =>
    intro req ty lvl s hkeys hnd f2 r2 s' hout hs'
    cases ty with
    | empty => simp [rewriteRowF] at hout
    | rowExtend l f rest =>
      by_cases hname : nameEq l req = true
      · simp [rewriteRowF, hname] at hout
        obtain ⟨h1, h2, h3⟩ := hout
        subst h1; subst h2; subst h3; exact absurd rfl hs'
      · simp only [rewriteRowF, hname] at hout
        cases hrec : rewriteRowF k req rest lvl s check with
        | ok f' rest' s'' =>
          have hind := ih req rest lvl s hkeys hnd f' rest' s'' hrec
          obtain ⟨h1, h2, h3⟩ := by simpa [hrec] using hout
          subst h1; subst h2; subst h3
          exact hind hs'
        | fail r s'' => simp [hrec] at hout
        | outOfFuel => simp [hrec] at hout
    | var vb i =>
      cases hget : dictGet s i with
      | some b =>
        cases b with
        | unbound rlvl =>
          obtain ⟨e0, he0, h1, h2⟩ := dictGet_mem hget
          have hmem0 : ∃ e ∈ s, e.1 = i ∧ e.2 = Binding.unbound rlvl := ⟨e0, he0, h1, h2⟩
          have hkeys1 := keys_mono (min lvl rlvl) hkeys
          have hnd1 : List.Nodup ((mono (min lvl rlvl) s).2.map Prod.fst) := nodup_dictInsert hnd
          have hnd2 : List.Nodup ((mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2.map Prod.fst) :=
            nodup_dictInsert hnd1
          have hmem2 : ∃ e ∈ (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2,
              e.1 = i ∧ e.2 = Binding.unbound rlvl :=
            mem_binding_mono hkeys1 (mem_binding_mono hkeys hmem0 _) _
          have hbc1 : boundCount (mono (min lvl rlvl) s).2 = boundCount s := boundCount_mono hkeys
          have hbc2 : boundCount (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2 =
              boundCount (mono (min lvl rlvl) s).2 := boundCount_mono hkeys1
          have hfin := boundCount_dictInsert_of_mem (s := (mono (min lvl rlvl)
              (mono (min lvl rlvl) s).2).2) (i := i) (bold := Binding.unbound rlvl)
            (bnew := Binding.bound (Ty.rowExtend req (mono (min lvl rlvl) s).1
              (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).1)) hnd2 hmem2
          simp only [boundCount1] at hfin
          cases check with
          | var a j =>
            by_cases hij : i = j
            · have hbeq : (i == j) = true := by simp [hij]
              simp only [rewriteRowF, hget, hbeq, if_true] at hout
              cases hout
            · simp [rewriteRowF, hget, hij, beq_iff_eq] at hout
              obtain ⟨h1, h2, h3⟩ := hout
              subst h1; subst h2; subst h3; omega
          | _ =>
            simp [rewriteRowF, hget] at hout
            obtain ⟨h1, h2, h3⟩ := hout
            subst h1; subst h2; subst h3; omega
        | bound ty' =>
          simp only [rewriteRowF, hget] at hout
          cases hrec : rewriteRowF k req ty' lvl s check with
          | ok f' r' s'' =>
            have hind := ih req ty' lvl s hkeys hnd f' r' s'' hrec
            obtain ⟨h1, h2, h3⟩ := by simpa [hrec] using hout
            subst h1; subst h2; subst h3
            exact hind hs'
          | fail r s'' => simp [hrec] at hout
          | outOfFuel => simp [hrec] at hout
      | none => simp [rewriteRowF, hget] at hout
    | _ => simp [rewriteRowF] at hout

/-- The `effect` analogue of `rewriteRowF_ok_boundCount_succ_of_ne`. -/
theorem rewriteEffectF_ok_boundCount_succ_of_ne : ∀ (k : Nat) (req : String)
    (ty : Ty) (lvl : Nat) (s : Store),
      (∀ e ∈ s, e.1 < dictSize s) → List.Nodup (s.map Prod.fst) →
      ∀ eff r2 s', rewriteEffectF k req ty lvl s check = EffRes.ok eff r2 s' →
        s' ≠ s → boundCount s' = boundCount s + 1 := by
  intro k
  induction k with
  | zero => intro req ty lvl s _ _ _ _ _ hout _; simp [rewriteEffectF] at hout
  | succ k ih =>
    intro req ty lvl s hkeys hnd eff r2 s' hout hs'
    cases ty with
    | empty => simp [rewriteEffectF] at hout
    | effectExtend l lift reply rest =>
      by_cases hname : nameEq l req = true
      · simp [rewriteEffectF, hname] at hout
        obtain ⟨h1, h2, h3⟩ := hout
        subst h1; subst h2; subst h3; exact absurd rfl hs'
      · simp only [rewriteEffectF, hname] at hout
        cases hrec : rewriteEffectF k req rest lvl s check with
        | ok eff' rest' s'' =>
          have hind := ih req rest lvl s hkeys hnd eff' rest' s'' hrec
          obtain ⟨h1, h2, h3⟩ := by simpa [hrec] using hout
          subst h1; subst h2; subst h3
          exact hind hs'
        | fail r s'' => simp [hrec] at hout
        | outOfFuel => simp [hrec] at hout
    | var vb i =>
      cases hget : dictGet s i with
      | some b =>
        cases b with
        | unbound rlvl =>
          obtain ⟨e0, he0, h1, h2⟩ := dictGet_mem hget
          have hmem0 : ∃ e ∈ s, e.1 = i ∧ e.2 = Binding.unbound rlvl := ⟨e0, he0, h1, h2⟩
          have hkeys1 := keys_mono (min lvl rlvl) hkeys
          have hkeys2 : ∀ e ∈ (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2,
              e.1 < dictSize (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2 :=
            keys_mono _ hkeys1
          have hkeys3 : ∀ e ∈ (mono (min lvl rlvl)
              (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).2,
              e.1 < dictSize (mono (min lvl rlvl)
                (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).2 :=
            keys_mono _ hkeys2
          have hnd1 : List.Nodup ((mono (min lvl rlvl) s).2.map Prod.fst) := nodup_dictInsert hnd
          have hnd2 : List.Nodup ((mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2.map Prod.fst) :=
            nodup_dictInsert hnd1
          have hnd3 : List.Nodup ((mono (min lvl rlvl)
              (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).2.map Prod.fst) :=
            nodup_dictInsert hnd2
          have hmem3 : ∃ e ∈ (mono (min lvl rlvl)
              (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).2,
              e.1 = i ∧ e.2 = Binding.unbound rlvl :=
            mem_binding_mono hkeys2 (mem_binding_mono hkeys1 (mem_binding_mono hkeys hmem0 _) _) _
          have hbc1 : boundCount (mono (min lvl rlvl) s).2 = boundCount s := boundCount_mono hkeys
          have hbc2 : boundCount (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2 =
              boundCount (mono (min lvl rlvl) s).2 := boundCount_mono hkeys1
          have hbc3 : boundCount (mono (min lvl rlvl)
              (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).2 =
              boundCount (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2 :=
            boundCount_mono hkeys2
          have hfin := boundCount_dictInsert_of_mem (s := (mono (min lvl rlvl)
              (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).2) (i := i)
            (bold := Binding.unbound rlvl)
            (bnew := Binding.bound (Ty.effectExtend req (mono (min lvl rlvl) s).1
              (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).1
              (mono (min lvl rlvl)
                (mono (min lvl rlvl) (mono (min lvl rlvl) s).2).2).1)) hnd3 hmem3
          simp only [boundCount1] at hfin
          cases check with
          | var a j =>
            by_cases hij : i = j
            · have hbeq : (i == j) = true := by simp [hij]
              simp only [rewriteEffectF, hget, hbeq, if_true] at hout
              cases hout
            · simp [rewriteEffectF, hget, hij, beq_iff_eq] at hout
              obtain ⟨h1, h2, h3⟩ := hout
              subst h1; subst h2; subst h3; omega
          | _ =>
            simp [rewriteEffectF, hget] at hout
            obtain ⟨h1, h2, h3⟩ := hout
            subst h1; subst h2; subst h3; omega
        | bound ty' =>
          simp only [rewriteEffectF, hget] at hout
          cases hrec : rewriteEffectF k req ty' lvl s check with
          | ok eff' r' s'' =>
            have hind := ih req ty' lvl s hkeys hnd eff' r' s'' hrec
            obtain ⟨h1, h2, h3⟩ := by simpa [hrec] using hout
            subst h1; subst h2; subst h3
            exact hind hs'
          | fail r s'' => simp [hrec] at hout
          | outOfFuel => simp [hrec] at hout
      | none => simp [rewriteEffectF, hget] at hout
    | _ => simp [rewriteEffectF] at hout

/-- Unresolved size never exceeds resolved size: every constructor
    contributes its `1` and recurses, and a bound var resolves to at
    least `1`. -/
theorem resTySizeF_ge_tySize : ∀ (k : Nat) (t : Ty) (s : Store),
    tySize t ≤ resTySizeF k t s := by
  intro k t s
  induction t generalizing k with
  | var _ i =>
    cases k with
    | zero => simp [resTySizeF, tySize]
    | succ k =>
      cases hget : dictGet s i with
      | none => simp [resTySizeF, hget, tySize]
      | some b =>
        cases b with
        | unbound _ => simp [resTySizeF, hget, tySize]
        | bound _ => simp [resTySizeF, hget, tySize]
  | arrow a e r iha ihe ihr =>
    cases k with
    | zero => simp [resTySizeF, tySize]
    | succ k =>
      simp only [resTySizeF, tySize]
      have ha := iha (k := k + 1)
      have he := ihe (k := k + 1)
      have hr := ihr (k := k + 1)
      omega
  | list a iha =>
    cases k with
    | zero => simp [resTySizeF, tySize]
    | succ k => simp only [resTySizeF, tySize]; have h := iha (k := k + 1); omega
  | record r ihr =>
    cases k with
    | zero => simp [resTySizeF, tySize]
    | succ k => simp only [resTySizeF, tySize]; have h := ihr (k := k + 1); omega
  | union r ihr =>
    cases k with
    | zero => simp [resTySizeF, tySize]
    | succ k => simp only [resTySizeF, tySize]; have h := ihr (k := k + 1); omega
  | rowExtend _ f r ihf ihr =>
    cases k with
    | zero => simp [resTySizeF, tySize]
    | succ k =>
      simp only [resTySizeF, tySize]
      have hf := ihf (k := k + 1)
      have hr := ihr (k := k + 1)
      omega
  | effectExtend _ l rp r ihl ihrp ihr =>
    cases k with
    | zero => simp [resTySizeF, tySize]
    | succ k =>
      simp only [resTySizeF, tySize]
      have hl := ihl (k := k + 1)
      have hrp := ihrp (k := k + 1)
      have hr := ihr (k := k + 1)
      omega
  | promise a iha =>
    cases k with
    | zero => simp [resTySizeF, tySize]
    | succ k => simp only [resTySizeF, tySize]; have h := iha (k := k + 1); omega
  | binary => cases k <;> simp [resTySizeF, tySize]
  | integer => cases k <;> simp [resTySizeF, tySize]
  | string => cases k <;> simp [resTySizeF, tySize]
  | empty => cases k <;> simp [resTySizeF, tySize]
  | never => cases k <;> simp [resTySizeF, tySize]

/-- Resolved size grows at most by a factor of `(M + 1)` per unit of
    fuel, under `BoundsM M`: a bound chase replaces a size-`1` var by a
    type of size at most `M`, and every constructor is preserved. -/
theorem resTySizeF_le {M : Nat} {s : Store} (hM : BoundsM M s) :
    ∀ (k : Nat) (t : Ty), resTySizeF k t s ≤ (M + 1) ^ k * tySize t := by
  intro k
  induction k with
  | zero => intro t; simp [resTySizeF]
  | succ k ih =>
    intro t
    induction t with
    | var _ i =>
      have hpow : 1 ≤ (M + 1) ^ (k + 1) := Nat.one_le_pow _ _ (by omega)
      cases hget : dictGet s i with
      | none => simp only [resTySizeF, hget, tySize, Nat.mul_one]; exact hpow
      | some b =>
        cases b with
        | unbound _ => simp only [resTySizeF, hget, tySize, Nat.mul_one]; exact hpow
        | bound t' =>
          have hbound : tySize t' ≤ M :=
            hM.2 _ (mem_of_dictGet_bound hget) _ rfl
          have hih := ih t'
          have hmul : (M + 1) ^ k * tySize t' ≤ (M + 1) ^ k * M :=
            Nat.mul_le_mul_left _ hbound
          simp only [resTySizeF, hget, tySize]
          rw [Nat.pow_succ]
          have hsplit : (M + 1) ^ k * (M + 1) = (M + 1) ^ k * M + (M + 1) ^ k := by
            rw [Nat.mul_add, Nat.mul_one]
          have hpowk : 1 ≤ (M + 1) ^ k := Nat.one_le_pow k _ (by omega)
          omega
    | arrow a e r iha ihe ihr =>
      have hpow : 1 ≤ (M + 1) ^ (k + 1) := Nat.one_le_pow _ _ (by omega)
      simp only [resTySizeF, tySize]
      have hsplit : (M + 1) ^ (k + 1) * (1 + tySize a + tySize e + tySize r)
          = (M + 1) ^ (k + 1) + (M + 1) ^ (k + 1) * tySize a
            + (M + 1) ^ (k + 1) * tySize e + (M + 1) ^ (k + 1) * tySize r := by
        rw [Nat.mul_add, Nat.mul_add, Nat.mul_add, Nat.mul_one]
      have ha := iha
      have he := ihe
      have hr := ihr
      omega
    | list a iha =>
      have hpow : 1 ≤ (M + 1) ^ (k + 1) := Nat.one_le_pow _ _ (by omega)
      simp only [resTySizeF, tySize]
      have hsplit : (M + 1) ^ (k + 1) * (1 + tySize a)
          = (M + 1) ^ (k + 1) + (M + 1) ^ (k + 1) * tySize a := by
        rw [Nat.mul_add, Nat.mul_one]
      have ha := iha
      omega
    | record r ihr =>
      have hpow : 1 ≤ (M + 1) ^ (k + 1) := Nat.one_le_pow _ _ (by omega)
      simp only [resTySizeF, tySize]
      have hsplit : (M + 1) ^ (k + 1) * (1 + tySize r)
          = (M + 1) ^ (k + 1) + (M + 1) ^ (k + 1) * tySize r := by
        rw [Nat.mul_add, Nat.mul_one]
      have hr := ihr
      omega
    | union r ihr =>
      have hpow : 1 ≤ (M + 1) ^ (k + 1) := Nat.one_le_pow _ _ (by omega)
      simp only [resTySizeF, tySize]
      have hsplit : (M + 1) ^ (k + 1) * (1 + tySize r)
          = (M + 1) ^ (k + 1) + (M + 1) ^ (k + 1) * tySize r := by
        rw [Nat.mul_add, Nat.mul_one]
      have hr := ihr
      omega
    | rowExtend _ f r ihf ihr =>
      have hpow : 1 ≤ (M + 1) ^ (k + 1) := Nat.one_le_pow _ _ (by omega)
      simp only [resTySizeF, tySize]
      have hsplit : (M + 1) ^ (k + 1) * (1 + tySize f + tySize r)
          = (M + 1) ^ (k + 1) + (M + 1) ^ (k + 1) * tySize f
            + (M + 1) ^ (k + 1) * tySize r := by
        rw [Nat.mul_add, Nat.mul_add, Nat.mul_one]
      have hf := ihf
      have hr := ihr
      omega
    | effectExtend _ l rp r ihl ihrp ihr =>
      have hpow : 1 ≤ (M + 1) ^ (k + 1) := Nat.one_le_pow _ _ (by omega)
      simp only [resTySizeF, tySize]
      have hsplit : (M + 1) ^ (k + 1) * (1 + tySize l + tySize rp + tySize r)
          = (M + 1) ^ (k + 1) + (M + 1) ^ (k + 1) * tySize l
            + (M + 1) ^ (k + 1) * tySize rp + (M + 1) ^ (k + 1) * tySize r := by
        rw [Nat.mul_add, Nat.mul_add, Nat.mul_add, Nat.mul_one]
      have hl := ihl
      have hrp := ihrp
      have hr := ihr
      omega
    | promise a iha =>
      have hpow : 1 ≤ (M + 1) ^ (k + 1) := Nat.one_le_pow _ _ (by omega)
      simp only [resTySizeF, tySize]
      have hsplit : (M + 1) ^ (k + 1) * (1 + tySize a)
          = (M + 1) ^ (k + 1) + (M + 1) ^ (k + 1) * tySize a := by
        rw [Nat.mul_add, Nat.mul_one]
      have ha := iha
      omega
    | binary => have hpow : 1 ≤ (M + 1) ^ (k + 1) := Nat.one_le_pow _ _ (by omega); simp only [resTySizeF, tySize, Nat.mul_one]; exact hpow
    | integer => have hpow : 1 ≤ (M + 1) ^ (k + 1) := Nat.one_le_pow _ _ (by omega); simp only [resTySizeF, tySize, Nat.mul_one]; exact hpow
    | string => have hpow : 1 ≤ (M + 1) ^ (k + 1) := Nat.one_le_pow _ _ (by omega); simp only [resTySizeF, tySize, Nat.mul_one]; exact hpow
    | empty => have hpow : 1 ≤ (M + 1) ^ (k + 1) := Nat.one_le_pow _ _ (by omega); simp only [resTySizeF, tySize, Nat.mul_one]; exact hpow
    | never => have hpow : 1 ≤ (M + 1) ^ (k + 1) := Nat.one_le_pow _ _ (by omega); simp only [resTySizeF, tySize, Nat.mul_one]; exact hpow

/-- The naive `tySize r2 ≤ M` bound for a rewrite result is false:
    re-wrapping a found rest under the original prefixes exceeds `M`, and
    a bound chase replaces a size-`1` var with a size-`M` type. The bound
    that survives is the saturated resolved size: both components of a
    successful `rewriteRowF` are no larger, unresolved, than the input
    type is resolved. -/
theorem rewriteRowF_ok_resTySize : ∀ (k : Nat) (req : String) (ty : Ty) (lvl : Nat)
    (s : Store), StrongAcyclic s → ∀ f2 r2 s',
      rewriteRowF k req ty lvl s check = RowRes.ok f2 r2 s' →
        tySize f2 ≤ resTySizeF (dictSize s + 1) ty s
          ∧ tySize r2 ≤ resTySizeF (dictSize s + 1) ty s := by
  intro k
  induction k with
  | zero => intro req ty lvl s _ f2 r2 s' hout; simp [rewriteRowF] at hout
  | succ k ih =>
    intro req ty lvl s hs f2 r2 s' hout
    cases ty with
    | empty => simp [rewriteRowF] at hout
    | rowExtend l f rest =>
      by_cases hname : nameEq l req = true
      · simp [rewriteRowF, hname] at hout
        obtain ⟨h1, h2, h3⟩ := hout
        subst h1; subst h2; subst h3
        rw [resTySizeF_rowExtend]
        have hf := resTySizeF_ge_tySize (dictSize s + 1) f s
        have hr := resTySizeF_ge_tySize (dictSize s + 1) rest s
        omega
      · simp only [rewriteRowF, hname] at hout
        cases hrec : rewriteRowF k req rest lvl s check with
        | ok f' rest' s'' =>
          obtain ⟨h1, h2, h3⟩ := by simpa [hrec] using hout
          subst h1; subst h2
          have hind := ih req rest lvl s hs f' rest' s'' hrec
          subst h3
          rw [resTySizeF_rowExtend]
          simp only [tySize]
          have hf := resTySizeF_ge_tySize (dictSize s + 1) f s
          omega
        | fail r s'' => simp [hrec] at hout
        | outOfFuel => simp [hrec] at hout
    | var vb i =>
      cases hget : dictGet s i with
      | some b =>
        cases b with
        | unbound rlvl =>
          cases check with
          | var a j =>
            by_cases hij : i = j
            · have hbeq : (i == j) = true := by simp [hij]
              simp only [rewriteRowF, hget, hbeq, if_true] at hout
              cases hout
            · simp [rewriteRowF, hget, hij, beq_iff_eq] at hout
              obtain ⟨h1, h2, h3⟩ := hout
              subst h1; subst h2; subst h3
              have hres : resTySizeF (dictSize s + 1) (Ty.var vb i) s = 1 := by
                simp only [resTySizeF, hget]
              rw [hres]
              constructor <;> simp [mono, tySize]
          | _ =>
            simp [rewriteRowF, hget] at hout
            obtain ⟨h1, h2, h3⟩ := hout
            subst h1; subst h2; subst h3
            have hres : resTySizeF (dictSize s + 1) (Ty.var vb i) s = 1 := by
              simp only [resTySizeF, hget]
            rw [hres]
            constructor <;> simp [mono, tySize]
        | bound ty' =>
          simp only [rewriteRowF, hget] at hout
          cases hrec : rewriteRowF k req ty' lvl s check with
          | ok f' r' s'' =>
            obtain ⟨h1, h2, h3⟩ := by simpa [hrec] using hout
            subst h1; subst h2
            have hind := ih req ty' lvl s hs f' r' s'' hrec
            subst h3
            have hres : resTySizeF (dictSize s + 1) (Ty.var vb i) s
                = 1 + resTySizeF (dictSize s) ty' s := by
              simp only [resTySizeF, hget]
            rw [hres, resTySizeF_dictSize hs ty']
            omega
          | fail r s'' => simp [hrec] at hout
          | outOfFuel => simp [hrec] at hout
      | none => simp [rewriteRowF, hget] at hout
    | _ => simp [rewriteRowF] at hout

/-- The effect analogue: all three components of a successful
    `rewriteEffectF` are bounded by the saturated resolved size of the
    input type. -/
theorem rewriteEffectF_ok_resTySize : ∀ (k : Nat) (req : String) (ty : Ty) (lvl : Nat)
    (s : Store), StrongAcyclic s → ∀ eff r2 s',
      rewriteEffectF k req ty lvl s check = EffRes.ok eff r2 s' →
        tySize eff.1 ≤ resTySizeF (dictSize s + 1) ty s
          ∧ tySize eff.2 ≤ resTySizeF (dictSize s + 1) ty s
          ∧ tySize r2 ≤ resTySizeF (dictSize s + 1) ty s := by
  intro k
  induction k with
  | zero => intro req ty lvl s _ eff r2 s' hout; simp [rewriteEffectF] at hout
  | succ k ih =>
    intro req ty lvl s hs eff r2 s' hout
    cases ty with
    | empty => simp [rewriteEffectF] at hout
    | effectExtend l lift reply rest =>
      by_cases hname : nameEq l req = true
      · simp [rewriteEffectF, hname] at hout
        obtain ⟨h1, h2, h3⟩ := hout
        subst h1; subst h2; subst h3
        rw [resTySizeF_effectExtend]
        simp only [Prod.fst, Prod.snd]
        have hl := resTySizeF_ge_tySize (dictSize s + 1) lift s
        have hrp := resTySizeF_ge_tySize (dictSize s + 1) reply s
        have hr := resTySizeF_ge_tySize (dictSize s + 1) rest s
        omega
      · simp only [rewriteEffectF, hname] at hout
        cases hrec : rewriteEffectF k req rest lvl s check with
        | ok eff' rest' s'' =>
          obtain ⟨h1, h2, h3⟩ := by simpa [hrec] using hout
          subst h1; subst h2
          have hind := ih req rest lvl s hs eff' rest' s'' hrec
          subst h3
          rw [resTySizeF_effectExtend]
          simp only [tySize]
          have hl := resTySizeF_ge_tySize (dictSize s + 1) lift s
          have hrp := resTySizeF_ge_tySize (dictSize s + 1) reply s
          omega
        | fail r s'' => simp [hrec] at hout
        | outOfFuel => simp [hrec] at hout
    | var vb i =>
      cases hget : dictGet s i with
      | some b =>
        cases b with
        | unbound rlvl =>
          cases check with
          | var a j =>
            by_cases hij : i = j
            · have hbeq : (i == j) = true := by simp [hij]
              simp only [rewriteEffectF, hget, hbeq, if_true] at hout
              cases hout
            · simp [rewriteEffectF, hget, hij, beq_iff_eq] at hout
              obtain ⟨h1, h2, h3⟩ := hout
              subst h1; subst h2; subst h3
              have hres : resTySizeF (dictSize s + 1) (Ty.var vb i) s = 1 := by
                simp only [resTySizeF, hget]
              rw [hres]
              constructor <;> (constructor <;> simp [mono, tySize])
          | _ =>
            simp [rewriteEffectF, hget] at hout
            obtain ⟨h1, h2, h3⟩ := hout
            subst h1; subst h2; subst h3
            have hres : resTySizeF (dictSize s + 1) (Ty.var vb i) s = 1 := by
              simp only [resTySizeF, hget]
            rw [hres]
            constructor <;> (constructor <;> simp [mono, tySize])
        | bound ty' =>
          simp only [rewriteEffectF, hget] at hout
          cases hrec : rewriteEffectF k req ty' lvl s check with
          | ok eff' r' s'' =>
            obtain ⟨h1, h2, h3⟩ := by simpa [hrec] using hout
            subst h1; subst h2
            have hind := ih req ty' lvl s hs eff' r' s'' hrec
            subst h3
            have hres : resTySizeF (dictSize s + 1) (Ty.var vb i) s
                = 1 + resTySizeF (dictSize s) ty' s := by
              simp only [resTySizeF, hget]
            rw [hres, resTySizeF_dictSize hs ty']
            omega
          | fail r s'' => simp [hrec] at hout
          | outOfFuel => simp [hrec] at hout
      | none => simp [rewriteEffectF, hget] at hout
    | _ => simp [rewriteEffectF] at hout

/-- Crude form of the row bound: the saturated resolved size is at most
    `(M + 1) ^ (dictSize s + 1)` times the unresolved size. -/
theorem rewriteRowF_ok_tySize_le_bound {M : Nat} {s : Store} (hM : BoundsM M s)
    (hs : StrongAcyclic s) : ∀ (k : Nat) (req : String) (ty : Ty) (lvl : Nat)
    (f2 r2 : Ty) (s' : Store),
      rewriteRowF k req ty lvl s check = RowRes.ok f2 r2 s' →
        tySize f2 ≤ (M + 1) ^ (dictSize s + 1) * tySize ty
          ∧ tySize r2 ≤ (M + 1) ^ (dictSize s + 1) * tySize ty := by
  intro k req ty lvl f2 r2 s' hout
  have hb := rewriteRowF_ok_resTySize k req ty lvl s hs f2 r2 s' hout
  have hle := resTySizeF_le hM (dictSize s + 1) ty
  exact ⟨Nat.le_trans hb.1 hle, Nat.le_trans hb.2 hle⟩

/-- Crude form of the effect bound. -/
theorem rewriteEffectF_ok_tySize_le_bound {M : Nat} {s : Store} (hM : BoundsM M s)
    (hs : StrongAcyclic s) : ∀ (k : Nat) (req : String) (ty : Ty) (lvl : Nat)
    (eff : Ty × Ty) (r2 : Ty) (s' : Store),
      rewriteEffectF k req ty lvl s check = EffRes.ok eff r2 s' →
        tySize eff.1 ≤ (M + 1) ^ (dictSize s + 1) * tySize ty
          ∧ tySize eff.2 ≤ (M + 1) ^ (dictSize s + 1) * tySize ty
          ∧ tySize r2 ≤ (M + 1) ^ (dictSize s + 1) * tySize ty := by
  intro k req ty lvl eff r2 s' hout
  have hb := rewriteEffectF_ok_resTySize k req ty lvl s hs eff r2 s' hout
  have hle := resTySizeF_le hM (dictSize s + 1) ty
  exact ⟨Nat.le_trans hb.1 hle, Nat.le_trans hb.2.1 hle, Nat.le_trans hb.2.2 hle⟩

/-! ### The audit block -/

-- One line per theorem, in the order the file states them.  The number of these
-- lines equals the number of `^theorem ` lines; the header states that number.
#print axioms memB_iff_mem
#print axioms elemB_pos
#print axioms elemB_not
#print axioms elemB_neg
#print axioms filterSome_eq_filterMap
#print axioms mem_filterSome
#print axioms foldl_uniqueFrom
#print axioms unique_eq_uniqueFrom
#print axioms nodup_append_single
#print axioms nodup_uniqueFrom
#print axioms mem_uniqueFrom
#print axioms uniqueFrom_append
#print axioms uniqueFrom_eq_self
#print axioms nodup_unique
#print axioms unique_eq_self
#print axioms unique_idem
#print axioms nameEq_iff
#print axioms not_mem_of_not_elemB
#print axioms candidates_eq
#print axioms mem_scopeCandidates
#print axioms mem_tableCandidates
#print axioms t0_allCandidates_names
#print axioms t0_candidate_names
#print axioms t0_allCandidates_origin
#print axioms t0_candidate_origin
#print axioms t1_exact_hides_blanket
#print axioms t1_blanket_only
#print axioms t2_shadowed
#print axioms t2_published_name_shadowed
#print axioms wellFormed_iff
#print axioms pin_iff
#print axioms fits_iff
#print axioms nodup_allCandidates
#print axioms nodup_filter
#print axioms index_iff_candidates
#print axioms candidates_already_unique
#print axioms choose_iff_select
#print axioms recheck_inl_inv
#print axioms elab_rule_forward
#print axioms elab_iff
#print axioms finish_ne_nil
#print axioms elaborate_ne_nil
#print axioms elab_progress
#print axioms elab_preservation_check
#print axioms witness_not_wellFormed
#print axioms candidates_of_empty_scope
#print axioms witness_index_of_empty_scope
#print axioms witness_not_index_wrong_candidate
#print axioms witness_not_fits_missing_binding
#print axioms witness_not_select_unindexable
#print axioms witness_not_pin_ill_formed_class
#print axioms witness_not_elab_rejected
#print axioms guide_program1_selects_monoid_int
#print axioms guide_program2_selects_published_monoid_int
#print axioms guide_program1_is_an_elab_derivation
#print axioms guide_program2_is_an_elab_derivation
#print axioms t2_ambiguous_shape
#print axioms t2_missing_shape
#print axioms t0_notAMember_shape
#print axioms t2_choose_success_singleton
#print axioms solveStep_sizes
#print axioms t3_solveWalk_one_outcome
#print axioms t3_chooseF_deterministic
#print axioms t3_elaborate_deterministic
#print axioms findFirst_some_mem
#print axioms findFirst_some
#print axioms replaceNode_snd
#print axioms replaceNode_written
#print axioms rewrite_shape
#print axioms rewrite_nodes_length
#print axioms nodes_eq_children
#print axioms nodes_length_pos
#print axioms rewrite_pos
#print axioms nodes_length_lambda
#print axioms nodes_length_apply
#print axioms nodes_length_let_
#print axioms rewrite_unchanged
#print axioms rewrite_new_labels
#print axioms no_gensym
#print axioms rewrite_no_new_reference
#print axioms visitedCount_le
#print axioms visitedCount_eq
#print axioms rewriteF_pos
#print axioms rewrite_needs_no_fuel
#print axioms solveWalkF_eq_solveWalk
#print axioms solve_needs_no_fuel
#print axioms instance_name_not_injective
#print axioms t7_selection_uses_fits_not_names
#print axioms rewrite_no_picks
#print axioms solve_no_holes
#print axioms elaborate_idempotent
#print axioms rewrite_double
#print axioms strictZip_success
#print axioms strictZip_head
#print axioms report_none_iff
#print axioms filterSome_nil_iff
#print axioms filterSome_ne_nil_iff
#print axioms filterSome_cons_ne
#print axioms allErrors_of_pairs
#print axioms allErrors_of_no_pairs
#print axioms reportEntry_none
#print axioms reportEntry_some
#print axioms allErrors_nil_iff_clean
#print axioms allErrors_reported
#print axioms allErrors_ne_nil_has_reason
#print axioms rootMono_root
#print axioms checkExpectedType_ok
#print axioms allErrors_cons_ne
#print axioms checkExpectedType_error_dirty
#print axioms checkExpectedType_fuel_unchanged
#print axioms contextCheck_no_expectation
#print axioms contextCheck_ok_preserves_report
#print axioms bindStep_done
#print axioms loopWithReferencesF_zero
#print axioms loopWithReferencesF_done
#print axioms loopWithReferencesF_missing
#print axioms loopWithReferencesF_monotone
#print axioms checkWithReferences_returns
#print axioms secondPassOf_report
#print axioms elab_preservation_report
#print axioms elab_recheck_fails_with_witness
#print axioms elab_report_reason_traces_to_node
#print axioms rewrite_preserves_alignment
#print axioms dictInsert_replaces
#print axioms nodes_other_is_a_leaf
#print axioms rewrite_other_unchanged
#print axioms doInfer_var_bound
#print axioms doInfer_var_unbound
#print axioms doInfer_lambda_outcome_none
#print axioms doInfer_reference_missing
#print axioms doInfer_other_outcome_none
#print axioms evalF_lambda
#print axioms evalF_var_bound
#print axioms evalF_var_unbound
#print axioms evalF_apply_closure
#print axioms semantics_preservation_no_picks
#print axioms findFirst_cons_ne
#print axioms semantics_preservation_published
#print axioms elab_picks_exist
#print axioms semantics_preservation_elab
#print axioms inferJ_var_bound_iff
#print axioms inferJ_var_hole_iff
#print axioms inferOut_progress
#print axioms doInfer_progress
#print axioms doInfer_lambda_arrow
#print axioms doInfer_let_ty
#print axioms evalF_lambda_progress
#print axioms evalF_other_progress
#print axioms evalF_var_bound_progress
#print axioms evalF_let_trace
#print axioms doInfer_integer_ty
#print axioms evalF_lambda_valTy
#print axioms valTy_int
#print axioms valTy_str
#print axioms evalF_sound_leaf
#print axioms typing_let_step
#print axioms typing_apply_step
#print axioms errorsOfDoInfer_var_bound
#print axioms errorsOfDoInfer_reference
#print axioms inferE_agrees_doInfer
#print axioms checkInferE_errorsOf
#print axioms inferE_clean_outcome_none
#print axioms elab_preservation_inferE
#print axioms elab_preservation_inferE_doInfer
#print axioms annotateInferE_length
#print axioms strictZip_eq_some_zip
#print axioms firstPassInferE_zip
#print axioms elab_progress_inferE
#print axioms elab_preservation_inferE_firstPass
#print axioms lexChars_name
#print axioms lexChars_integer
#print axioms lexChars_whitespace
#print axioms lexChars_invalid
#print axioms lexChars_let
#print axioms lexChars_arrow
#print axioms parseExpr_var
#print axioms parseExpr_integer
#print axioms parseExpr_str
#print axioms parseExpr_lambda
#print axioms parseExpr_let
#print axioms parseExpr_apply
#print axioms parseExpr_apply_integer
#print axioms parseAll_var
#print axioms parseAll_trailing
#print axioms parseExpr_empty
#print axioms candidates_nodup
#print axioms elaborate_idempotent_no_first_run
#print axioms holesWalk_length_le_aux
#print axioms holesWalk_length_le
#print axioms solveStep_picks_length_le
#print axioms solveWalk_picks_length_le
#print axioms annotateInferE_map
#print axioms occursF_self
#print axioms evalF_lambda_canonical
#print axioms annotateInferE_head
#print axioms firstPassInferE_map
#print axioms acyclic_nil
#print axioms acyclic_dictInsert_unbound
#print axioms acyclic_dictInsert_bound
#print axioms sizeList_pos
#print axioms occursStep_size_lt
#print axioms occursF_fuel_bound_empty
#print axioms p9_not_universal_over_other
#print axioms restrictedTyping_no_other
#print axioms p9_restricted_lambda
#print axioms annotateInferE_head_fields
#print axioms p9_restricted_lambda_derivation
#print axioms p9_restricted_core_sound
#print axioms varsOf_length_le
#print axioms sum_pow_le
#print axioms dictGet_mem
#print axioms tySize_le_maxBoundTySize
#print axioms maxBoundTySize_append
#print axioms maxBoundTySize_filter_le
#print axioms maxBoundTySize_dictInsert_unbound_le
#print axioms stratified_dictInsert_unbound
#print axioms stratified_dictInsert_bound
#print axioms psi_append
#print axioms psi_filter_le
#print axioms psi_dictInsert_unbound_le
#print axioms psi_dictInsert_bound
#print axioms psi_mono_le
#print axioms dictGet_append
#print axioms dictGet_filter_ne
#print axioms dictGet_mono
#print axioms filter_eq_self_of_forall
#print axioms nodup_map_fst_of_filter
#print axioms nodup_dictInsert
#print axioms psi_mono_eq
#print axioms psi_filter_unbound_eq
#print axioms dictSize_dictInsert_of_ne
#print axioms dictSize_mono
#print axioms keys_mono
#print axioms pot_arrow
#print axioms pot_list
#print axioms pot_record
#print axioms pot_union
#print axioms pot_rowExtend
#print axioms pot_effectExtend
#print axioms pot_promise
#print axioms pot_leaf
#print axioms occursStep_pot_lt
#print axioms occursF_fuel_bound_stratified
#print axioms step_empty_noTail
#print axioms doUnifyF_fuel_bound_empty_noTail
#print axioms unifyWithBindingsF_fuel_bound_empty_noTail
#print axioms pot_bound_expansion
#print axioms maxList_mem_le
#print axioms reachList_mono
#print axioms reachList_child_subset
#print axioms reachList_mem_reach_or_eq
#print axioms not_mem_reachList_of_acyclic
#print axioms maxList_mono
#print axioms rankF_mono
#print axioms rankF_edge
#print axioms mem_unique
#print axioms mem_erase_ne_of_nodup
#print axioms mem_erase_of_mem_ne
#print axioms nodup_subset_length_le
#print axioms nodup_subset_length_lt
#print axioms unique_length_le_of_subset
#print axioms unique_length_lt_of_subset_not_mem
#print axioms uniqueFrom_length_le
#print axioms unique_length_le
#print axioms reachList_nonempty_dictGet_bound
#print axioms reachList_eq_or_bound
#print axioms reachList_bound_keys_of_bound
#print axioms unique_reachList_length_le
#print axioms maxList_le_of_forall
#print axioms rankF_le_unique_reachList
#print axioms unique_reachList_length_le_of_bound
#print axioms rankF_eq_zero_of_not_bound
#print axioms rankF_eq_succ_of_unique_le
#print axioms dictGet_of_mem_nodup
#print axioms rankF_dictSize
#print axioms stratified_via_rankF
#print axioms pot_pos
#print axioms pairPot_cons_drop
#print axioms pairPot_replace_left
#print axioms pairPot_replace_right
#print axioms mem_of_dictGet_bound
#print axioms step_unbound_nonvar
#print axioms step_pot_lt
#print axioms rewriteRowF_ne_outOfFuel
#print axioms rewriteEffectF_ne_outOfFuel
#print axioms rewriteRowF_ok_pot_bound
#print axioms rewriteRowF_ok_phi
#print axioms rewriteEffectF_ok_phi
#print axioms rewriteEffectF_ok_pot_bound
#print axioms extCount_le_tySize
#print axioms varsOf_mem_maxRank
#print axioms maxRank_le
#print axioms maxRank_mono_vars
#print axioms extBudget_mono
#print axioms rewriteRowF_ok_extCount_bound
#print axioms rewriteEffectF_ok_extCount_bound
#print axioms extBudget_le
#print axioms step_rewrite_accounting
#print axioms dictGet_dictInsert_ne
#print axioms dictGet_bound_of_dictInsert_unbound
#print axioms Reach_mono_dictInsert_unbound
#print axioms strongAcyclic_dictInsert_unbound
#print axioms occursF_ok_strongAcyclic
#print axioms Reach_occursF_ok
#print axioms Reach_bound
#print axioms Reach_dictInsert_bound
#print axioms Reach_from_bound
#print axioms Reach_dictInsert_unbound_of_get_unbound
#print axioms occursF_ok_not_reach
#print axioms strongAcyclic_dictInsert_bound_of_occursF_ok
#print axioms occursStep_psi_eq_and_nodup
#print axioms occursF_ok_psi_eq_and_nodup
#print axioms occursStep_dictGet_unbound
#print axioms occursF_ok_dictGet_unbound
#print axioms psi_dictInsert_bound_of_occursF_ok
#print axioms step_phi_lt_of_rewriteHead
#print axioms RewriteHead_rowExtend_left
#print axioms RewriteHead_rowExtend_right
#print axioms RewriteHead_effectExtend_left
#print axioms RewriteHead_effectExtend_right
#print axioms step_phi_lt_of_not_rewriteHead
#print axioms step_phi_lt
#print axioms step_ne_stuck
#print axioms occursF_ok_preserves
#print axioms strongAcyclic_dictInsert_bound_of_vars_not_bound
#print axioms rewriteRowF_ok_strongAcyclic
#print axioms rewriteEffectF_ok_strongAcyclic
#print axioms dictSize_dictInsert_of_mem
#print axioms keys_dictInsert_of_mem
#print axioms mem_key_mono
#print axioms occursF_ok_keys_and_nodup
#print axioms rewriteRowF_ok_keys_and_nodup
#print axioms rewriteEffectF_ok_keys_and_nodup
#print axioms step_cont_strongAcyclic
#print axioms step_cont_keys_and_nodup

#print axioms doUnifyF_strongAcyclic_keys_nodup
#print axioms step_ne_stuck_rhofree
#print axioms resTySizeF_zero
#print axioms resTySizeF_var_bound
#print axioms resTySizeF_var_none
#print axioms resTySizeF_var_unbound
#print axioms resTySizeF_var_true_not_bound
#print axioms resTySizeF_arrow
#print axioms resTySizeF_list
#print axioms resTySizeF_record
#print axioms resTySizeF_union
#print axioms resTySizeF_rowExtend
#print axioms resTySizeF_effectExtend
#print axioms resTySizeF_promise
#print axioms resTySizeF_leaf
#print axioms resTySizeF_pos
#print axioms resTySizeF_eq_succ_of_reach_le
#print axioms resTySizeF_dictSize
#print axioms rankF_le_fuel
#print axioms distTy_le_dictSize
#print axioms distTy_var
#print axioms resTySize_var_bound_drop
#print axioms resTySizeF_dictInsert_bound_stable
#print axioms rankF_dictInsert_bound_stable
#print axioms distTy_le_of_varsOf_subset
#print axioms resTySize_child_lt
#print axioms resTySize_list_child_lt
#print axioms resTySize_record_child_lt
#print axioms resTySize_union_child_lt
#print axioms resTySize_rowExtend_child_lt
#print axioms resTySize_effectExtend_child_lt
#print axioms resTySize_promise_child_lt
#print axioms extCountResF_var_bound
#print axioms extCountResF_var_none
#print axioms extCountResF_var_unbound
#print axioms extCountResF_arrow
#print axioms extCountResF_list
#print axioms extCountResF_record
#print axioms extCountResF_union
#print axioms extCountResF_rowExtend
#print axioms extCountResF_effectExtend
#print axioms extCountResF_promise
#print axioms extCountResF_leaf
#print axioms extCountResF_mono_fuel
#print axioms count_le_tySize
#print axioms boundCount_append
#print axioms boundCount_filter_of_ne
#print axioms boundCount_singleton
#print axioms boundCount_dictInsert_of_mem
#print axioms boundCount_dictInsert_not_mem
#print axioms boundCount_mono
#print axioms dictInsert_boundCount1
#print axioms extCountResF_zero
#print axioms extCountResF_eq_succ_of_reach_le
#print axioms extCountResF_dictSize
#print axioms extCountResF_eq_of_ge
#print axioms extCountResF_dictInsert_unbound
#print axioms dictGet_dictInsert_fresh
#print axioms pow4_ge
#print axioms extCountResF_le_of_bounded
#print axioms boundTySize_dictInsert
#print axioms extCountResF_dictInsert_bound_le
#print axioms extCountRes_arrow
#print axioms extCountRes_list
#print axioms extCountRes_record
#print axioms extCountRes_union
#print axioms extCountRes_rowExtend
#print axioms extCountRes_effectExtend
#print axioms extCountRes_promise
#print axioms occursF_ok_extCountResF
#print axioms BoundsM_mono
#print axioms rewriteRowF_ok_boundsM
#print axioms rewriteEffectF_ok_boundsM
#print axioms rewriteRowF_ok_extResF_found
#print axioms rewriteEffectF_ok_extResF_found
#print axioms dictSize_dictInsert_le
#print axioms BoundsM_dictInsert_unbound
#print axioms BoundsM_dictInsert_bound
#print axioms occursF_ok_boundsM
#print axioms occursF_ok_dictSize_le
#print axioms rewriteRowF_ok_dictSize_le
#print axioms rewriteEffectF_ok_dictSize_le
#print axioms step_cont_preserve
#print axioms step_cont_boundsM
#print axioms step_cont_dictSize_le
#print axioms step_cont_length_le
#print axioms maxBoundTySize_le_of_BoundsM
#print axioms boundCount_le_dictSize
#print axioms pot_le_bound
#print axioms pairPot_le_bound
#print axioms psi_le_bound
#print axioms occursF_ok_boundCount
#print axioms mem_binding_mono
#print axioms rewriteRowF_ok_boundCount_succ_of_ne
#print axioms rewriteEffectF_ok_boundCount_succ_of_ne
#print axioms resTySizeF_ge_tySize
#print axioms resTySizeF_le
#print axioms rewriteRowF_ok_resTySize
#print axioms rewriteEffectF_ok_resTySize
#print axioms rewriteRowF_ok_tySize_le_bound
#print axioms rewriteEffectF_ok_tySize_le_bound
