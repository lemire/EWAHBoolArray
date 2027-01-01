/-!
A model of the EWAH buffer and of the C++ code that writes to it.

The model is parameterized by the word width `W` and by the capacity of a marker word, so it
covers `uint16_t`, `uint32_t` and `uint64_t`. Names follow `include/ewah/ewah-inl.h`.

It is adapted from the proofs of the Java library (JavaEWAH): both libraries have the same
canonical encoding.
-/
namespace Ewah

/-- Word width and marker capacities. -/
structure Limits (W : Nat) where
  maxRun : Nat
  maxLit : Nat
  width : 1 < W
  runPos : 0 < maxRun
  litPos : 0 < maxLit

def limits64 : Limits 64 := ⟨2 ^ 32 - 1, 2 ^ 31 - 1, by decide, by decide, by decide⟩
def limits32 : Limits 32 := ⟨2 ^ 16 - 1, 2 ^ 15 - 1, by decide, by decide, by decide⟩
def limits16 : Limits 16 := ⟨2 ^ 8 - 1, 2 ^ 7 - 1, by decide, by decide, by decide⟩

/-- A marker word (running bit, running length) with the literal words after it.
The number of literal words is `lits.length`. -/
structure Marker (W : Nat) where
  bit : Bool
  run : Nat
  lits : List (BitVec W)
deriving DecidableEq

/-- The buffer. `cur` is the marker at `lastRLW`; `prev` holds the earlier
markers, most recent first. Equal values mean equal words in the C++ buffer
and equal `lastRLW`. -/
structure Buf (W : Nat) where
  prev : List (Marker W)
  cur : Marker W
deriving DecidableEq

structure Bitmap (W : Nat) where
  size : Nat
  buf : Buf W
deriving DecidableEq

variable {W : Nat}

/-- The word that a run of `v` stands for: 0 or ~0. -/
def fill (v : Bool) : BitVec W := if v then BitVec.allOnes W else 0#W

/-- `isClean` -/
def clean (w : BitVec W) : Bool := w = 0#W || w = BitVec.allOnes W

def emptyBuf : Buf W := ⟨[], ⟨false, 0, []⟩⟩

/-! ### Appending words -/

/-- `buffer.push_back(marker); lastRLW = ...` -/
def Buf.push (b : Buf W) (m : Marker W) : Buf W := ⟨b.cur :: b.prev, m⟩

/-- `addEmptyWord` -/
def addEmptyWord (L : Limits W) (b : Buf W) (v : Bool) : Buf W :=
  let bit := if b.cur.lits = [] ∧ b.cur.run = 0 then v else b.cur.bit
  if b.cur.lits = [] ∧ bit = v ∧ b.cur.run < L.maxRun then
    { b with cur := ⟨bit, b.cur.run + 1, b.cur.lits⟩ }
  else b.push ⟨v, 1, []⟩

/-- `addLiteralWord` -/
def addLiteralWord (L : Limits W) (b : Buf W) (w : BitVec W) : Buf W :=
  if b.cur.lits.length ≥ L.maxLit then b.push ⟨false, 0, [w]⟩
  else { b with cur := { b.cur with lits := b.cur.lits ++ [w] } }

/-- `addWord` -/
def addWord (L : Limits W) (b : Buf W) (w : BitVec W) : Buf W :=
  if w = 0#W then addEmptyWord L b false
  else if w = BitVec.allOnes W then addEmptyWord L b true
  else addLiteralWord L b w

/-- The trailing `while` and `if` of `fastaddStreamOfEmptyWords`. -/
def pushRuns (L : Limits W) (b : Buf W) (v : Bool) (n : Nat) : Buf W :=
  if n ≥ L.maxRun then pushRuns L (b.push ⟨v, L.maxRun, []⟩) v (n - L.maxRun)
  else if n > 0 then b.push ⟨v, n, []⟩
  else b
termination_by n
decreasing_by have := L.runPos; omega

/-- `fastaddStreamOfEmptyWords` -/
def fastaddStreamOfEmptyWords (L : Limits W) (b : Buf W) (v : Bool) (n : Nat) : Buf W :=
  if n = 0 then b
  else
    let b :=
      if b.cur.bit ≠ v ∧ b.cur.run = 0 ∧ b.cur.lits = [] then { b with cur := { b.cur with bit := v } }
      else if b.cur.lits ≠ [] ∨ b.cur.bit ≠ v then b.push ⟨v, 0, []⟩
      else b
    let canAdd := if n < L.maxRun - b.cur.run then n else L.maxRun - b.cur.run
    pushRuns L { b with cur := { b.cur with run := b.cur.run + canAdd } } v (n - canAdd)

/-- `fastaddStreamOfDirtyWords` -/
def fastaddStreamOfDirtyWords (L : Limits W) (b : Buf W) (ws : List (BitVec W)) : Buf W :=
  if ws = [] then b
  else
    let canAdd := min ws.length (L.maxLit - b.cur.lits.length)
    let c : Buf W := { b with cur := { b.cur with lits := b.cur.lits ++ ws.take canAdd } }
    if ws.drop canAdd = [] then c
    else fastaddStreamOfDirtyWords L (c.push ⟨false, 0, []⟩) (ws.drop canAdd)
termination_by (ws.length, b.cur.lits.length)
decreasing_by
  rename_i h _
  have h1 := L.litPos
  have h2 : 0 < ws.length := List.length_pos_iff.2 h
  simp only [Buf.push, List.length_drop, List.length_nil, Prod.lex_def]
  omega

/-- `writePackedLiteralWords` and `addLongStreamOfWords`: words equal to 0 or ~0 go in runs. Here
`ws` has the words after the optional negation. -/
def writeLiteralWords (L : Limits W) (b : Buf W) (ws : List (BitVec W)) : Buf W :=
  let c := fastaddStreamOfDirtyWords L b (ws.takeWhile (!clean ·))
  match _h : ws.dropWhile (!clean ·) with
  | [] => c
  | w :: rest => writeLiteralWords L (fastaddStreamOfEmptyWords L c (w ≠ 0#W) 1) rest
termination_by ws.length
decreasing_by
  have := (List.dropWhile_sublist (l := ws) (!clean ·)).length_le
  rw [_h] at this; simp at this; omega

/-! ### The last word -/

/-- Number of words needed for `size` bits. -/
def totalWords (W size : Nat) : Nat := (size + W - 1) / W

/-- The bits of the last partial word that are in use. -/
def tailMask (W size : Nat) : BitVec W := BitVec.allOnes W >>> (W - size % W)

/-- Drop the last literal word and decrement the literal count. -/
def Buf.dropLit (b : Buf W) : Buf W := { b with cur := { b.cur with lits := b.cur.lits.dropLast } }

/-- Update the last literal word (`orLastWord`, `andLastWord`). -/
def Buf.mapLast (b : Buf W) (f : BitVec W → BitVec W) : Buf W :=
  match b.cur.lits.getLast? with
  | none => b
  | some w => { b with cur := { b.cur with lits := b.cur.lits.dropLast ++ [f w] } }

/-- `packLastWord` -/
def packLastWord (L : Limits W) (b : Buf W) : Buf W :=
  match b.cur.lits.getLast? with
  | none => b
  | some w => if clean w then addEmptyWord L b.dropLit (w ≠ 0#W) else b

/-- `lastWordToLiteral`; `mask` has the bits in use -/
def lastWordToLiteral (L : Limits W) (b : Buf W) (mask : BitVec W) : Buf W :=
  let c : Buf W :=
    if b.cur.run > 1 then { b with cur := { b.cur with run := b.cur.run - 1 } }
    else match b.prev with
      | [] => emptyBuf
      | m :: ms => ⟨ms, m⟩
  addLiteralWord L c (if b.cur.run > 0 ∧ b.cur.bit then mask else 0#W)

/-- `maskLastWord`, for a bitmap of `size` bits -/
def maskLastWord (L : Limits W) (b : Buf W) (size : Nat) : Buf W :=
  if size % W = 0 then b
  else if b.cur.lits ≠ [] then b.mapLast (· &&& tailMask W size)
  else lastWordToLiteral L b (tailMask W size)

/-- The first half of `padWith`: fill the last word. -/
def fillLastWord (L : Limits W) (b : Bitmap W) (size : Nat) (v : Bool) : Bitmap W :=
  let used := b.size % W
  if used = 0 then b
  else
    let c := if b.buf.cur.lits = [] then lastWordToLiteral L b.buf (tailMask W b.size) else b.buf
    let n := min (W - used) (size - b.size)
    let c := if v then c.mapLast (· ||| ((BitVec.allOnes W >>> (W - n)) <<< used)) else c
    ⟨b.size + n, if (b.size + n) % W = 0 then packLastWord L c else c⟩

/-- `padWith` -/
def padWith (L : Limits W) (b : Bitmap W) (size : Nat) (v : Bool) : Bitmap W :=
  if size ≤ b.size then b
  else
    let c := fillLastWord L b size v
    let words := size / W - c.size / W
    let d := fastaddStreamOfEmptyWords L c.buf v words
    ⟨size, if c.size + words * W < size then
        addLiteralWord L d (if v then tailMask W size else 0#W)
      else d⟩

/-- `padWithZeroes` -/
def padWithZeroes (L : Limits W) (b : Bitmap W) (size : Nat) : Bitmap W := padWith L b size false

/-- `addWord(newdata, bitsthatmatter)`, when the size is a multiple of `W` -/
def addWordBits (L : Limits W) (b : Bitmap W) (w : BitVec W) (bits : Nat) : Bitmap W :=
  if bits = 0 then b
  else if bits < W then ⟨b.size + bits, addLiteralWord L b.buf (w &&& tailMask W (b.size + bits))⟩
  else ⟨b.size + bits, addWord L b.buf w⟩

/-! ### Setting one bit -/

/-- The word with only bit `i % W` set. -/
def bitWord (W i : Nat) : BitVec W := 1#W <<< (i % W)

/-- `set(i)`, for `i ≥ size` -/
def set (L : Limits W) (b : Bitmap W) (i : Nat) : Bitmap W :=
  let dist := totalWords W (i + 1) - totalWords W b.size
  ⟨i + 1,
    if dist > 0 then
      let c :=
        if b.buf.cur.lits ≠ [] then packLastWord L b.buf
        else if b.size % W ≠ 0 ∧ b.buf.cur.bit = true then
          lastWordToLiteral L b.buf (tailMask W b.size)
        else b.buf
      addLiteralWord L (fastaddStreamOfEmptyWords L c false (dist - 1)) (bitWord W i)
    else
      let c := if b.buf.cur.lits = [] then lastWordToLiteral L b.buf (tailMask W b.size) else b.buf
      packLastWord L (c.mapLast (· ||| bitWord W i))⟩

/-! ### Negation -/

/-- The negation in place of a marker and its literal words. -/
def Marker.negate (m : Marker W) : Marker W :=
  ⟨decide (0 < m.run) && !m.bit, m.run, m.lits.map (~~~ ·)⟩

def Buf.negate (b : Buf W) : Buf W := ⟨b.prev.map Marker.negate, b.cur.negate⟩

/-- The test on consecutive markers in `inplace_logicalnot`. -/
def checkLink (L : Limits W) (p m : Marker W) : Bool :=
  decide (p.run + p.lits.length ≠ 0) && decide (m.run + m.lits.length ≠ 0) &&
  decide (if m.run = 0 then p.lits.length = L.maxLit
    else p.lits ≠ [] ∨ p.bit ≠ m.bit ∨ p.run = L.maxRun)

/-- The variable `packed` in `inplace_logicalnot`. -/
def checkPacked (L : Limits W) : List (Marker W) → Marker W → Bool
  | [], c => c.lits.all (!clean ·)
  | p :: ps, c => c.lits.all (!clean ·) && checkLink L p c && checkPacked L ps p

/-- The markers in buffer order. -/
def Buf.markers (b : Buf W) : List (Marker W) := b.prev.reverse ++ [b.cur]

/-- `repack` -/
def repack (L : Limits W) (b : Buf W) : Buf W :=
  b.markers.foldl
    (fun c m => writeLiteralWords L (fastaddStreamOfEmptyWords L c m.bit m.run) m.lits) emptyBuf

/-- `inplace_logicalnot` and `logicalnot`. A partial last word is put aside. -/
def logicalnot (L : Limits W) (b : Bitmap W) : Bitmap W :=
  let aside := b.size % W ≠ 0 ∧ b.buf.cur.lits ≠ []
  let c := if aside then b.buf.mapLast (fun _ => 1#W) else b.buf
  let d := if checkPacked L c.prev c.cur then c.negate else repack L c.negate
  let e := if aside then d.mapLast (fun _ => ~~~(b.buf.cur.lits.getLast?.getD 0#W)) else d
  ⟨b.size, maskLastWord L e b.size⟩

/-! ### Appending a bitmap -/

/-- Append markers as they are. -/
def Buf.pushAll (b : Buf W) (ms : List (Marker W)) : Buf W := ms.foldl Buf.push b

/-- The body of the `while` loop of `append`. -/
def addMarker (L : Limits W) (b : Buf W) (m : Marker W) : Buf W :=
  fastaddStreamOfDirtyWords L (fastaddStreamOfEmptyWords L b m.bit m.run) m.lits

/-- `canExtendWith` -/
def canExtendWith (L : Limits W) (b : Buf W) (m : Marker W) : Bool :=
  if m.run = 0 then b.cur.lits.length < L.maxLit
  else b.cur.lits = [] ∧ (b.cur.run = 0 ∨ (b.cur.bit = m.bit ∧ b.cur.run < L.maxRun))

/-- The `while` loop of `append`. -/
def absorb (L : Limits W) : Buf W → List (Marker W) → Buf W × List (Marker W)
  | b, [] => (b, [])
  | b, m :: ms => if canExtendWith L b m then absorb L (addMarker L b m) ms else (b, m :: ms)

/-- `append`, when the size of `a` is a multiple of `W` -/
def append (L : Limits W) (a x : Bitmap W) : Bitmap W :=
  if x.size = 0 then a
  else
    let y := if x.size % W ≠ 0 ∧ x.buf.cur.lits = [] then maskLastWord L x.buf x.size else x.buf
    let r := absorb L a.buf y.markers
    ⟨a.size + x.size, r.1.pushAll r.2⟩

end Ewah
