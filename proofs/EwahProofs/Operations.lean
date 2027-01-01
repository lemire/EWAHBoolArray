import EwahProofs.Tail

/-! The logical operations, the negation, `addWord` and `append` give canonical bitmaps. -/

namespace Ewah
variable {W : Nat}

/-! ### Writing literal words -/

theorem clean_run {w : BitVec W} (h : clean w = true) :
    ((fill (decide (w ≠ 0#W)), false) : Item W) = (w, !clean w) := by
  rw [← clean_eq_fill h, h]; rfl

/-- `writeLiteralWords` is repeated `addWord`. -/
theorem writeLiteralWords_eq (L : Limits W) (n : Nat) : ∀ (b : Buf W) (ws : List (BitVec W)),
    ws.length ≤ n → writeLiteralWords L b ws = addItems L b (ws.map fun w => (w, !clean w)) := by
  induction n with
  | zero =>
    intro b ws h
    have : ws = [] := List.eq_nil_of_length_eq_zero (by omega)
    subst this; unfold writeLiteralWords; simp [fastaddStreamOfDirtyWords, addItems]
  | succ n ih =>
    intro b ws hn
    have hsplit := List.takeWhile_append_dropWhile (p := fun w : BitVec W => !clean w) (l := ws)
    have hd : (ws.takeWhile (!clean ·)).map (·, true) =
        (ws.takeWhile (!clean ·)).map fun w => (w, !clean w) := by
      apply List.map_congr_left
      intro w hw
      have := List.all_eq_true.1 (List.all_takeWhile (l := ws) (p := (!clean ·))) w hw
      have hc : clean w = false := by simpa using this
      rw [hc]; rfl
    unfold writeLiteralWords
    simp only
    rw [fastaddStreamOfDirtyWords_eq, hd]
    split
    · rename_i h
      rw [h, List.append_nil] at hsplit
      rw [hsplit]
    · rename_i w rest h
      have hw : clean w = true := by
        have := List.head?_dropWhile_not (p := fun w : BitVec W => !clean w) (l := ws)
        rw [h] at this; simpa using this
      have hlen : rest.length ≤ n := by
        have := congrArg List.length hsplit
        rw [h] at this; simp at this; omega
      rw [ih _ _ hlen, fastaddStreamOfEmptyWords_eq]
      conv => rhs; rw [← hsplit, h, List.map_append, addItems_append, List.map_cons]
      rw [List.replicate_one, clean_run hw]
      rfl

/-! ### Streamed results -/

/-- Buffers written by the main loops of `logicaland`, `logicalor`, `logicalxor` and
`logicalandnot`, and by `repack`: they only use these functions. There is no condition on the
words, so this holds even if the inputs are not canonical. -/
inductive Streamed (L : Limits W) : Buf W → Prop
  | empty : Streamed L emptyBuf
  | word {b} (w : BitVec W) : Streamed L b → Streamed L (addWord L b w)
  | run {b} (v : Bool) (n : Nat) : Streamed L b → Streamed L (fastaddStreamOfEmptyWords L b v n)
  | literals {b} (ws : List (BitVec W)) : Streamed L b → Streamed L (writeLiteralWords L b ws)

theorem valid_words (ws : List (BitVec W)) : ∀ x ∈ ws.map fun w => (w, !clean w), Valid x := by
  intro x hx; simp at hx; obtain ⟨w, _, rfl⟩ := hx; exact valid_good w

theorem items_writeLiteralWords (L : Limits W) (b : Buf W) (ws : List (BitVec W)) :
    (writeLiteralWords L b ws).items = b.items ++ ws.map fun w => (w, !clean w) := by
  rw [writeLiteralWords_eq L _ b ws (Nat.le_refl _), items_addItems L _ (valid_words ws)]

theorem items_run (L : Limits W) (b : Buf W) (v : Bool) (n : Nat) :
    (fastaddStreamOfEmptyWords L b v n).items = b.items ++ List.replicate n (fill v, false) := by
  rw [fastaddStreamOfEmptyWords_eq, items_addItems L _ (valid_run v n)]

theorem Streamed.packed {L : Limits W} {b : Buf W} (h : Streamed L b) : b.Shape L ∧ Good b.items := by
  induction h with
  | empty => exact ⟨shape_empty L, by intro x hx; simp at hx⟩
  | word w _ ih =>
    rw [addWord_eq, items_addItem L _ (valid_good w)]
    exact ⟨shape_addItem ih.1 _, good_append ih.2 (good_word w)⟩
  | run v n _ ih =>
    rw [items_run, fastaddStreamOfEmptyWords_eq]
    exact ⟨shape_addItems ih.1 _, good_append ih.2 (good_run v n)⟩
  | literals ws _ ih =>
    rw [items_writeLiteralWords, writeLiteralWords_eq L _ _ ws (Nat.le_refl _)]
    refine ⟨shape_addItems ih.1 _, good_append ih.2 ?_⟩
    intro x hx; simp at hx; obtain ⟨_, _, rfl⟩ := hx; rfl

/-- `maskLastWord` gives a canonical bitmap when all complete words are packed. It keeps the bits. -/
theorem maskLastWord_canonical {L : Limits W} {b : Buf W} (sh : b.Shape L) {size : Nat}
    (hl : b.items.length = totalWords W size) (g : size % W = 0 → Good b.items)
    (g' : ∀ T x, b.items = T ++ [x] → Good T) :
    (Bitmap.mk size (maskLastWord L b size)).Canonical L ∧
    ∀ i < size, (Bitmap.mk size (maskLastWord L b size)).get i = bitAt b.items i := by
  by_cases hs : size % W = 0
  · rw [maskLastWord, ite_eq_left hs]
    exact ⟨canonical_full hs sh (g hs) (by rw [hl, totalWords_full L hs]), fun _ _ => rfl⟩
  · rw [totalWords_partial L hs] at hl
    rcases List.eq_nil_or_concat b.items with e | ⟨T, x, e⟩
    · rw [e] at hl; simp at hl
    · rw [List.concat_eq_append] at e
      have gT := g' T x e
      obtain ⟨p, hp, rfl, e1, -⟩ := cut_last sh e (tailMask W size)
      rw [e] at hl
      have hl : p.items.length = size / W := by simpa using hl
      rw [maskLastWord, ite_eq_right hs, e1]
      refine ⟨canonical_partial hs hp gT hl (mask_idem _ _), fun i hi => ?_⟩
      simp only [Bitmap.get, items_addLiteralWord, e]
      have := (lt_iff_words L i size).1 hi
      by_cases hq : i / W = p.items.length
      · rw [bitAt_right hq, bitAt_right hq]
        simp [getLsbD_tailMask L, show i % W < size % W by omega]
      · rw [bitAt_left (by omega), bitAt_left (by omega)]

/-- **AND, OR, XOR and AND NOT give canonical bitmaps**, if they write as many words as needed. -/
theorem streamed_canonical {L : Limits W} {b : Buf W} (h : Streamed L b) {size : Nat}
    (hl : b.items.length = totalWords W size) :
    (Bitmap.mk size (maskLastWord L b size)).Canonical L ∧
    ∀ i < size, (Bitmap.mk size (maskLastWord L b size)).get i = bitAt b.items i := by
  obtain ⟨sh, g⟩ := h.packed
  exact maskLastWord_canonical sh hl (fun _ => g)
    (fun T x e y hy => g y (by rw [e]; simp [hy]))

/-! ### `addWord` -/

theorem padWithZeroes_canonical {L : Limits W} {b : Bitmap W} (h : b.Canonical L) {size : Nat}
    (hlt : b.size < size) :
    (padWithZeroes L b size).Canonical L ∧ (padWithZeroes L b size).size = size ∧
    ∀ i < size, (padWithZeroes L b size).get i = (decide (i < b.size) && b.get i) := by
  obtain ⟨h1, h2, h3⟩ := padWith_canonical h hlt false
  refine ⟨h1, h2, fun i hi => ?_⟩
  rw [padWithZeroes, h3 i hi]; split <;> simp [*]

theorem addWordBits_canonical {L : Limits W} {b : Bitmap W} (h : b.Canonical L)
    (hs : b.size % W = 0) (w : BitVec W) {bits : Nat} (hb : bits ≤ W) :
    (addWordBits L b w bits).Canonical L := by
  have hW := L.width
  obtain ⟨g, l⟩ := canonical_items h hs
  have hdm := Nat.div_add_mod b.size W
  unfold addWordBits
  split
  · exact h
  · split
    · rename_i h0 hlt
      have hd := divmod L (b.size / W) bits hlt
      rw [show W * (b.size / W) + bits = b.size + bits by omega] at hd
      exact canonical_partial (by omega) h.1 g (by omega) (mask_idem _ _)
    · rename_i h0 hlt
      have hd := divmod L (b.size / W + 1) 0 (by omega)
      rw [show W * (b.size / W + 1) + 0 = b.size + bits by rw [Nat.mul_add]; omega] at hd
      rw [addWord_eq]
      have hi := items_addItem L b.buf (valid_good w)
      exact canonical_full hd.2 (shape_addItem h.1 _)
        (by rw [hi]; exact good_append g (good_word _)) (by rw [hi, hd.1]; simp [l])

/-! ### Negation -/

theorem itemsOf_append (a b : List (Marker W)) : itemsOf (a ++ b) = itemsOf a ++ itemsOf b := by
  simp [itemsOf]

theorem itemsOf_reverse (ps : List (Marker W)) : itemsOf ps.reverse = itemsRev ps := by
  induction ps with
  | nil => rfl
  | cons p ps ih => simp [itemsOf, itemsRev] at ih ⊢; rw [ih]


/-- The uncompressed words. -/
def Buf.words (b : Buf W) : List (BitVec W) := b.items.map Prod.fst

theorem words_negate_marker (m : Marker W) :
    m.negate.items.map Prod.fst = (m.items.map Prod.fst).map (~~~ ·) := by
  obtain ⟨bit, run, lits⟩ := m
  by_cases h : run = 0
  · simp [Marker.items, Marker.negate, h, Function.comp_def]
  · cases bit <;> simp [Marker.items, Marker.negate, Nat.pos_of_ne_zero h, fill, Function.comp_def]

theorem words_negate (b : Buf W) : b.negate.words = b.words.map (~~~ ·) := by
  have : ∀ ps : List (Marker W), (itemsRev (ps.map Marker.negate)).map Prod.fst =
      ((itemsRev ps).map Prod.fst).map (~~~ ·) := by
    intro ps
    induction ps with
    | nil => rfl
    | cons p ps ih => simp only [List.map_cons, itemsRev, List.map_append, ih, words_negate_marker]
  simp only [Buf.words, Buf.items, Buf.negate, List.map_append, this, words_negate_marker]

/-- The counters are stored as bit fields, so this always holds in C++. -/
def Buf.Fits (L : Limits W) (b : Buf W) : Prop :=
  ∀ m ∈ b.cur :: b.prev, m.run ≤ L.maxRun ∧ m.lits.length ≤ L.maxLit

theorem negate_ok {L : Limits W} {m : Marker W} (h : m.run ≤ L.maxRun ∧ m.lits.length ≤ L.maxLit) :
    m.negate.Ok L := by
  refine ⟨h.1, by simpa [Marker.negate] using h.2, fun h0 => ?_⟩
  have h0 : m.run = 0 := h0
  simp [Marker.negate, h0]

theorem negate_good {m : Marker W} (h : m.lits.all (!clean ·) = true) : Good m.negate.items := by
  refine good_append (good_run _ _) ?_
  intro x hx
  simp only [Marker.negate, List.map_map, List.mem_map] at hx
  obtain ⟨w, hw, rfl⟩ := hx
  have := List.all_eq_true.1 h w hw
  simpa [clean_not] using this

theorem negate_link {L : Limits W} {p m : Marker W} (h : checkLink L p m = true) :
    Link L p.negate m.negate := by
  simp only [checkLink, Bool.and_eq_true, decide_eq_true_eq] at h
  obtain ⟨⟨hp, hm⟩, h⟩ := h
  constructor
  · intro h0
    have h0 : m.run = 0 := h0
    rw [ite_eq_left h0] at h
    refine ⟨?_, by simpa [Marker.negate] using h⟩
    simp only [Marker.negate, ne_eq, List.map_eq_nil_iff]
    intro e; rw [e, h0] at hm; exact hm rfl
  · intro h0 hl
    have h0 : 0 < m.run := h0
    have hl : p.lits = [] := by simpa [Marker.negate] using hl
    rw [ite_eq_right (by omega)] at h
    have hr : 0 < p.run := by rw [hl] at hp; simp at hp; omega
    refine ⟨hr, fun hb => ?_⟩
    have hb : p.bit = m.bit := by simpa [Marker.negate, h0, hr] using hb
    rcases h with h | h | h
    · exact absurd hl h
    · exact absurd hb h
    · exact h

/-- If the check succeeds, then the negation in place is packed. -/
theorem negate_packed {L : Limits W} (ps : List (Marker W)) : ∀ c : Marker W,
    (∀ m ∈ c :: ps, m.run ≤ L.maxRun ∧ m.lits.length ≤ L.maxLit) → checkPacked L ps c = true →
    (Buf.negate ⟨ps, c⟩).Shape L ∧ Good (Buf.negate ⟨ps, c⟩).items := by
  induction ps with
  | nil =>
    intro c fits h
    exact ⟨negate_ok (fits c (by simp)), by simpa [Buf.items, Buf.negate, itemsRev] using negate_good h⟩
  | cons p ps ih =>
    intro c fits h
    simp only [checkPacked, Bool.and_eq_true] at h
    obtain ⟨h1, h2⟩ := ih p (fun m hm => fits m (List.mem_cons_of_mem _ hm)) h.2
    exact ⟨⟨negate_ok (fits c (by simp)), negate_link h.1.2, h1⟩, good_append h2 (negate_good h.1.1)⟩

theorem items_markers (b : Buf W) : itemsOf b.markers = b.items := by
  rw [Buf.markers, itemsOf_append, itemsOf_reverse]; simp [Buf.items, itemsOf]

/-- `repack` packs, and keeps the words. -/
theorem repack_spec (L : Limits W) (b : Buf W) :
    Streamed L (repack L b) ∧ (repack L b).words = b.words := by
  have key : ∀ (ms : List (Marker W)) (c : Buf W), Streamed L c →
      Streamed L (ms.foldl (fun c m =>
        writeLiteralWords L (fastaddStreamOfEmptyWords L c m.bit m.run) m.lits) c) ∧
      (ms.foldl (fun c m =>
        writeLiteralWords L (fastaddStreamOfEmptyWords L c m.bit m.run) m.lits) c).words =
        c.words ++ (itemsOf ms).map Prod.fst := by
    intro ms
    induction ms with
    | nil => intro c h; exact ⟨h, by simp [itemsOf]⟩
    | cons m ms ih =>
      intro c h
      obtain ⟨h1, h2⟩ := ih _ (.literals m.lits (.run m.bit m.run h))
      refine ⟨h1, ?_⟩
      rw [List.foldl_cons, h2]
      simp [Buf.words, items_writeLiteralWords, items_run, itemsOf, Marker.items, Function.comp_def]
  obtain ⟨h1, h2⟩ := key b.markers emptyBuf .empty
  refine ⟨h1, ?_⟩
  unfold repack
  rw [h2, items_markers]; rfl

theorem bitAt_words {S T : List (Item W)} (h : S.map Prod.fst = T.map Prod.fst) (i : Nat) :
    bitAt S i = bitAt T i := by simp only [bitAt, h]

theorem bitAt_negate {S T : List (Item W)} (L : Limits W)
    (h : S.map Prod.fst = (T.map Prod.fst).map (~~~ ·)) {i : Nat} (hi : i / W < T.length) :
    bitAt S i = !bitAt T i := by
  have hW : 0 < W := by have := L.width; omega
  rw [← bitAt_not hW hi]
  apply bitAt_words
  rw [h]; simp [Function.comp_def]

theorem items_snoc_literal {b : Buf W} (h : b.cur.lits ≠ []) :
    ∃ T w, b.items = T ++ [(w, true)] ∧ b.cur.lits.getLast? = some w ∧
      ∀ z, (b.mapLast fun _ => z).items = T ++ [(z, true)] := by
  obtain ⟨ps, ⟨bit, run, lits⟩⟩ := b
  rcases List.eq_nil_or_concat lits with e | ⟨l, w, e⟩
  · exact absurd e h
  · rw [List.concat_eq_append] at e
    subst e
    exact ⟨itemsRev ps ++ (List.replicate run (fill bit, false) ++ l.map (·, true)), w,
      by simp [Buf.items, Marker.items], by simp, by simp [Buf.mapLast, Buf.items, Marker.items]⟩

theorem fits_mapLast {L : Limits W} {b : Buf W} (h : b.Fits L) (f : BitVec W → BitVec W) :
    (b.mapLast f).Fits L := by
  unfold Buf.mapLast
  split
  · exact h
  · rename_i w e
    intro m hm
    rcases List.mem_cons.1 hm with rfl | hm
    · have := h b.cur (by simp)
      refine ⟨this.1, ?_⟩
      have hne : 0 < b.cur.lits.length := by
        apply List.length_pos_iff.2; intro e'; rw [e'] at e; simp at e
      simp; omega
    · exact h m (List.mem_cons_of_mem _ hm)

/-- **The negation is canonical, and it negates every bit**, even if the input is not canonical. -/
theorem logicalnot_canonical {L : Limits W} {b : Bitmap W} (fits : b.buf.Fits L)
    (hl : b.buf.items.length = totalWords W b.size) :
    (logicalnot L b).Canonical L ∧ ∀ i < b.size, (logicalnot L b).get i = !b.get i := by
  have hW := L.width
  -- the negation of all the words, packed
  have key : ∀ c : Buf W, c.Fits L → ∃ d, d.Shape L ∧ Good d.items ∧
      d.words = c.words.map (~~~ ·) ∧
      (if checkPacked L c.prev c.cur then c.negate else repack L c.negate) = d := by
    intro c hc
    refine ⟨_, ?_, ?_, ?_, rfl⟩ <;> split
    · rename_i h; exact (negate_packed c.prev c.cur hc h).1
    · exact (repack_spec L c.negate).1.packed.1
    · rename_i h; exact (negate_packed c.prev c.cur hc h).2
    · exact (repack_spec L c.negate).1.packed.2
    · exact words_negate c
    · rw [(repack_spec L c.negate).2, words_negate]
  have inside : ∀ i < b.size, i / W < b.buf.items.length := by
    intro i hi
    have := (lt_iff_words L i b.size).1 hi
    rw [hl]
    by_cases hs : b.size % W = 0
    · rw [totalWords_full L hs]; omega
    · rw [totalWords_partial L hs]; omega
  have done : ∀ e : Buf W, e.Shape L → e.words = b.buf.words.map (~~~ ·) →
      (b.size % W = 0 → Good e.items) → (∀ T x, e.items = T ++ [x] → Good T) →
      (Bitmap.mk b.size (maskLastWord L e b.size)).Canonical L ∧
      ∀ i < b.size, (Bitmap.mk b.size (maskLastWord L e b.size)).get i = !b.get i := by
    intro e h1 h2 h3 h4
    have hlen : e.items.length = b.buf.items.length := by
      simpa [Buf.words] using congrArg List.length h2
    obtain ⟨r1, r2⟩ := maskLastWord_canonical h1 (by rw [hlen, hl]) h3 h4
    refine ⟨r1, fun i hi => ?_⟩
    rw [r2 i hi]
    exact bitAt_negate L h2 (inside i hi)
  by_cases ha : b.size % W ≠ 0 ∧ b.buf.cur.lits ≠ []
  · obtain ⟨T, w, e1, e2, e3⟩ := items_snoc_literal ha.2
    obtain ⟨d, h1, h2, h3, h4⟩ := key (b.buf.mapLast fun _ => 1#W) (fits_mapLast fits _)
    have hx : logicalnot L b =
        ⟨b.size, maskLastWord L (d.mapLast fun _ => ~~~w) b.size⟩ := by
      simp only [logicalnot, ite_eq_left ha, h4, e2, Option.getD_some]
    -- the placeholder remains a literal
    have hone : clean (~~~(1#W)) = false := by
      rw [clean_not]
      exact not_clean (j := 0) (k := 1) hW (by simp; omega) (by simp [BitVec.getLsbD_one])
    have hd : ∃ S x, d.items = S ++ [x] ∧ x.1 = ~~~(1#W) ∧
        S.map Prod.fst = (T.map Prod.fst).map (~~~ ·) := by
      rw [Buf.words, Buf.words, e3] at h3
      rcases List.eq_nil_or_concat d.items with e | ⟨S, x, e⟩
      · rw [e] at h3; simp at h3
      · rw [List.concat_eq_append] at e
        rw [e] at h3
        simp only [List.map_append, List.map_cons, List.map_nil] at h3
        obtain ⟨a1, a2⟩ := List.append_inj' h3 rfl
        exact ⟨S, x, e, by simpa using a2, a1⟩
    obtain ⟨S, x, f1, f2, f3⟩ := hd
    have gS : Good S := fun y hy => h2 y (by rw [f1]; simp [hy])
    have hx2 : x = (~~~(1#W), true) := by
      have := h2 x (by rw [f1]; simp)
      rw [f2, hone] at this
      exact Prod.ext f2 this
    subst hx2
    obtain ⟨p, hp, rfl, -, hd⟩ := shape_snoc h1 f1
    rw [addItem_lit] at hd
    have he : (d.mapLast fun _ => ~~~w) = addLiteralWord L p (~~~w) := by
      rw [hd, mapLast_addLiteral]
    rw [hx, he]
    refine done _ (shape_addLiteralWord hp _) ?_ (fun h => absurd h ha.1) ?_
    · simp [Buf.words, items_addLiteralWord, e1, f3]
    · intro T' x' e'
      rw [items_addLiteralWord] at e'
      rw [← (List.append_inj' e' rfl).1]; exact gS
  · obtain ⟨d, h1, h2, h3, h4⟩ := key b.buf fits
    have hx : logicalnot L b = ⟨b.size, maskLastWord L d b.size⟩ := by
      simp only [logicalnot, ite_eq_right ha, h4]
    rw [hx]
    exact done d h1 h3 (fun _ => h2) (fun T x e y hy => h2 y (by rw [e]; simp [hy]))

/-! ### `append` -/

/-- `ms` may follow `c`. -/
def Follows (L : Limits W) : Marker W → List (Marker W) → Prop
  | _, [] => True
  | c, m :: ms => m.Ok L ∧ Link L c m ∧ Follows L m ms

theorem shape_pushAll {L : Limits W} {b : Buf W} {ms : List (Marker W)} (h : b.Shape L)
    (hf : Follows L b.cur ms) : (b.pushAll ms).Shape L := by
  induction ms generalizing b with
  | nil => exact h
  | cons m ms ih => exact ih (b := b.push m) ⟨hf.1, hf.2.1, h⟩ hf.2.2

theorem items_pushAll (b : Buf W) (ms : List (Marker W)) :
    (b.pushAll ms).items = b.items ++ itemsOf ms := by
  induction ms generalizing b with
  | nil => simp [Buf.pushAll, itemsOf]
  | cons m ms ih =>
    have := ih (b.push m)
    simp only [Buf.pushAll, List.foldl_cons] at this ⊢
    rw [this]; simp [Buf.push, Buf.items, itemsRev, itemsOf]

/-- A buffer split at a marker. -/
theorem shape_split {L : Limits W} {ps : List (Marker W)} {c : Marker W} (h : ShapeFrom L ps c) :
    ∀ ms, Follows L c ms → ∀ m post, ps.reverse ++ c :: ms = m :: post →
      m.Ok L ∧ Follows L m post := by
  induction ps generalizing c with
  | nil => intro ms hf m post e; simp at e; obtain ⟨rfl, rfl⟩ := e; exact ⟨h, hf⟩
  | cons p ps ih =>
    intro ms hf m post e
    exact ih h.2.2 (c :: ms) ⟨h.1, h.2.1, hf⟩ m post (by simpa using e)

theorem addMarker_eq (L : Limits W) (b : Buf W) (m : Marker W) :
    addMarker L b m = addItems L b m.items := by
  rw [addMarker, fastaddStreamOfDirtyWords_eq, fastaddStreamOfEmptyWords_eq, Marker.items, addItems_append]

theorem markers_ok {L : Limits W} {b : Buf W} (h : b.Shape L) :
    ∀ m post, b.markers = m :: post → m.Ok L ∧ Follows L m post := by
  intro m post e
  exact shape_split h [] trivial m post e

theorem absorb_spec (L : Limits W) (b : Buf W) (ms : List (Marker W)) :
    ∃ xs, ms = xs ++ (absorb L b ms).2 ∧ (absorb L b ms).1 = addItems L b (itemsOf xs) ∧
      ∀ n rest, (absorb L b ms).2 = n :: rest → canExtendWith L (absorb L b ms).1 n = false := by
  induction ms generalizing b with
  | nil => exact ⟨[], by simp [absorb, itemsOf, addItems]⟩
  | cons m ms ih =>
    rw [absorb]
    split
    · obtain ⟨xs, h1, h2, h3⟩ := ih (addMarker L b m)
      refine ⟨m :: xs, by rw [List.cons_append, ← h1], ?_, h3⟩
      rw [h2, addMarker_eq, ← addItems_append]; simp [itemsOf]
    · rename_i h
      refine ⟨[], rfl, rfl, fun n rest e => ?_⟩
      simp only [List.cons.injEq] at e; obtain ⟨rfl, _⟩ := e; simpa using h

theorem valid_items (m : Marker W) : ∀ x ∈ m.items, Valid x := by
  intro x hx
  rcases List.mem_append.1 hx with h | h
  · exact valid_run _ _ x h
  · exact valid_lits _ x h

theorem valid_itemsOf (ms : List (Marker W)) : ∀ x ∈ itemsOf ms, Valid x := by
  intro x hx
  obtain ⟨m, _, h⟩ := List.mem_flatMap.1 hx
  exact valid_items m x h

/-- Markers left after the loop: each one is not empty, and may follow the one before. -/
theorem rest_follows {L : Limits W} (xs : List (Marker W)) : ∀ (m : Marker W) (post : List (Marker W)),
    m.Ok L → (m.run = 0 → m.lits ≠ []) → Follows L m post → ∀ n rest, m :: post = xs ++ n :: rest →
      n.Ok L ∧ (n.run = 0 → n.lits ≠ []) ∧ Follows L n rest := by
  induction xs with
  | nil => intro m post h1 h2 h3 n rest e; simp at e; obtain ⟨rfl, rfl⟩ := e; exact ⟨h1, h2, h3⟩
  | cons x xs ih =>
    intro m post h1 h2 h3 n rest e
    rw [List.cons_append, List.cons.injEq] at e
    obtain ⟨-, e⟩ := e
    cases post with
    | nil => simp at e
    | cons q post => exact ih q post h3.1 (fun h => (h3.2.1.1 h).1) h3.2.2 n rest e

/-- The first marker of a nonempty buffer is not empty. -/
theorem first_nonempty {L : Limits W} {b : Buf W} (hne : b.items ≠ []) {m : Marker W}
    {post : List (Marker W)} (e : b.markers = m :: post) (hf : Follows L m post) :
    m.run = 0 → m.lits ≠ [] := by
  intro hr hl
  cases post with
  | nil =>
    apply hne; rw [← items_markers, e]; simp [itemsOf, Marker.items, hr, hl]
  | cons q post =>
    by_cases hq : q.run = 0
    · have := (hf.2.1.1 hq).2; have := L.litPos; simp [hl] at *; omega
    · have := (hf.2.1.2 (Nat.pos_of_ne_zero hq) hl).1; omega

/-- The loop, then the copy of the remaining markers. -/
theorem absorb_pushAll {L : Limits W} {a y : Buf W} (ha : a.Shape L) (hy : y.Shape L)
    (hne : y.items ≠ []) :
    ((absorb L a y.markers).1.pushAll (absorb L a y.markers).2).Shape L ∧
    ((absorb L a y.markers).1.pushAll (absorb L a y.markers).2).items = a.items ++ y.items := by
  obtain ⟨xs, h1, h2, h3⟩ := absorb_spec L a y.markers
  generalize absorb L a y.markers = r at *
  obtain ⟨c, rest⟩ := r
  simp only at h1 h2 h3 ⊢
  have hc : c.Shape L := h2 ▸ shape_addItems ha _
  have hsum : itemsOf xs ++ itemsOf rest = y.items := by
    rw [← itemsOf_append, ← h1, items_markers]
  constructor
  · apply shape_pushAll hc
    cases rest with
    | nil => trivial
    | cons n rest =>
      obtain ⟨m, post, e⟩ : ∃ m post, y.markers = m :: post := by
        cases e : y.markers with
        | nil => simp [Buf.markers] at e
        | cons m post => exact ⟨m, post, rfl⟩
      obtain ⟨o1, o2⟩ := markers_ok hy m post e
      obtain ⟨n1, n2, n3⟩ := rest_follows xs m post o1 (first_nonempty hne e o2) o2 n rest (e ▸ h1)
      refine ⟨n1, ⟨fun h0 => ⟨n2 h0, ?_⟩, fun h0 hl => ?_⟩, n3⟩
      · have := h3 n rest rfl
        simp only [canExtendWith, h0, ite_true, decide_eq_false_iff_not] at this
        have := (ShapeFrom.ok hc).2.1
        omega
      · have := h3 n rest rfl
        rw [canExtendWith, ite_eq_right (by omega)] at this
        simp only [hl, true_and, decide_eq_false_iff_not, not_or] at this
        refine ⟨by omega, fun hb => ?_⟩
        have h4 := (ShapeFrom.ok hc).1
        have h5 : ¬ c.cur.run < L.maxRun := fun h => this.2 ⟨hb, h⟩
        omega
  · rw [items_pushAll, h2, items_addItems L _ (valid_itemsOf xs), List.append_assoc, hsum]

/-- **`append` is canonical**, and it concatenates the bits. -/
theorem append_canonical {L : Limits W} {a x : Bitmap W} (ha : a.Canonical L) (hx : x.Canonical L)
    (hs : a.size % W = 0) :
    (append L a x).Canonical L ∧ (append L a x).size = a.size + x.size ∧
    ∀ i < a.size + x.size,
      (append L a x).get i = if i < a.size then a.get i else x.get (i - a.size) := by
  have hW := L.width
  by_cases h0 : x.size = 0
  · have : append L a x = a := by simp [append, h0]
    rw [this]
    exact ⟨ha, by omega, fun i hi => by rw [ite_eq_left (by omega)]⟩
  · obtain ⟨g, l⟩ := canonical_items ha hs
    have hda := Nat.div_add_mod a.size W
    have hlit : ¬ (x.size % W ≠ 0 ∧ x.buf.cur.lits = []) := by
      rintro ⟨h1, h2⟩
      obtain ⟨p, w, -, -, -, -, e⟩ := canonical_last hx h1
      rw [e] at h2; exact lits_addLiteral_ne L p w h2
    have ⟨sh, T, t, e, gT, lT, ht⟩ := hx
    have hne : x.buf.items ≠ [] := by
      intro h
      rw [h] at e
      obtain ⟨rfl, rfl⟩ := List.append_eq_nil_iff.1 e.symm
      by_cases hm : x.size % W = 0
      · have := Nat.div_add_mod x.size W
        rw [← lT, hm] at this; simp at this; omega
      · rw [ite_eq_right hm] at ht; obtain ⟨_, h, _⟩ := ht; simp at h
    obtain ⟨r1, r2⟩ := absorb_pushAll ha.1 sh hne
    have hr : append L a x =
        ⟨a.size + x.size, (absorb L a.buf x.buf.markers).1.pushAll (absorb L a.buf x.buf.markers).2⟩ := by
      simp only [append, ite_eq_right h0, ite_eq_right hlit]
    have hmod : (a.size + x.size) % W = x.size % W := by
      rw [← hda, hs, Nat.add_zero, Nat.mul_add_mod]
    have hdiv : (a.size + x.size) / W = a.size / W + x.size / W := by
      conv => lhs; rw [← hda, hs, Nat.add_zero]
      rw [Nat.mul_add_div (by omega)]
    rw [hr]
    refine ⟨⟨r1, a.buf.items ++ T, t, by rw [r2, e, List.append_assoc], good_append g gT,
      by simp [l, lT, hdiv], ?_⟩, rfl, fun i hi => ?_⟩
    · simp only [hmod]
      split
      · rename_i h; rwa [ite_eq_left h] at ht
      · rename_i h
        rw [ite_eq_right h] at ht
        obtain ⟨w, h1, h2⟩ := ht
        exact ⟨w, h1, by rw [← h2]; simp only [tailMask, hmod]; rw [BitVec.and_assoc, BitVec.and_self]⟩
    · simp only [Bitmap.get, r2]
      split
      · rename_i hlt
        have := (lt_iff_words L i a.size).1 hlt
        exact bitAt_left (by omega)
      · rename_i hge
        have e1 : i = W * (a.size / W) + (i - a.size) := by omega
        have d1 : i / W = a.size / W + (i - a.size) / W := by
          conv => lhs; rw [e1]
          exact Nat.mul_add_div (by omega) _ _
        have d2 : i % W = (i - a.size) % W := by
          conv => lhs; rw [e1]
          exact Nat.mul_add_mod _ _ _
        simp only [bitAt, List.getD, List.map_append]
        have d3 : a.buf.items.length ≤ i / W := by rw [l, d1]; exact Nat.le_add_right _ _
        have d4 : i / W - a.buf.items.length = (i - a.size) / W := by
          rw [l, d1]; exact Nat.add_sub_cancel_left _ _
        rw [List.getElem?_append_right (by simpa using d3), d2, List.length_map, d4]

/-! ### Summary

Canonical bitmaps of the same size are identical, buffer included, if and only if they have the
same bits. The theorem `canonical_unique` holds in particular for `limits16`, `limits32` and
`limits64`. -/
theorem canonical_iff (L : Limits W) {a b : Bitmap W} (ha : a.Canonical L) (hb : b.Canonical L)
    (hsize : a.size = b.size) : a = b ↔ ∀ i < a.size, a.get i = b.get i :=
  ⟨fun h _ _ => by rw [h], canonical_unique L ha hb hsize⟩

end Ewah
