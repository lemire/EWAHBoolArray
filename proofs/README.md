# Proof that the encoding is canonical

This directory has a [Lean 4](https://lean-lang.org) proof that the library keeps
its bitmaps in a canonical form: two bitmaps with the same `sizeInBits()` and the
same set bits have identical buffers, word for word. The Java library
([JavaEWAH](https://github.com/lemire/javaewah)) has the same canonical form, and
these proofs are adapted from it.

## The canonical encoding

Let `W` be the number of bits per word.

1. The markers describe exactly `ceil(sizeInBits / W)` words.
2. A complete word equal to 0 or ~0 is in a run. Other complete words are
   literal words.
3. If `sizeInBits` is not a multiple of `W`, then the last word is a literal word,
   even if it is zero. Its unused bits are zero.
4. There are as few markers as possible.
5. A marker with an empty run has a running bit of 0.
6. Only an empty bitmap has an empty marker: its buffer is a single zero.

## Content

* `EwahProofs/Model.lean`: a transcription of the C++ code.
* `EwahProofs/Encoding.lean`: the definition of the canonical form
  (`Bitmap.Canonical`), the proof that it is unique (`canonical_unique`), and the
  functions that append words.
* `EwahProofs/Tail.lean`: `set` (`set_canonical`) and the extension of a bitmap.
* `EwahProofs/Operations.lean`:
  - AND, OR, XOR and AND NOT (`streamed_canonical`): any sequence of calls to the
    append functions followed by `maskLastWord` gives a canonical bitmap. There is
    no condition on the words, so it holds even if the inputs are not canonical.
  - `logicalnot` and `inplace_logicalnot` (`logicalnot_canonical`): the result is
    canonical and has the negated bits, even if the input is not canonical.
  - `append` (`append_canonical`), `padWithZeroes` (`padWithZeroes_canonical`) and
    `addWord` (`addWordBits_canonical`), for canonical inputs.

The proofs are generic: they apply to 16-bit, 32-bit and 64-bit words.

## What is not proved

* The model is written by hand: if you change the functions above, please update
  `Model.lean`.
* The model uses lists and unbounded integers: memory safety, integer overflows
  and running time are out of scope.
* We do not model the loops that merge two bitmaps. We assume that they write
  through the append functions, and that they write as many words as
  `sizeInBits()` requires. That they compute the right bits is covered by the
  unit tests (see `testCanonicalEncoding` and `testCanonicalUpdates`).

## Bitmaps that may not be canonical

* `addStreamOfDirtyWords`, `addStreamOfNegatedDirtyWords` and the other
  `addStream` functions trust the caller, and so does `setSizeInBits`.
* `read` and `readBuffer` keep the buffer as it is. Older versions of the library
  could write bitmaps that are not canonical: they remain valid. The logical
  operations check every literal word so that their result is canonical even then.

Also, `sizeInBits()` is part of the bitmap: `{1}` stored with 10 bits and `{1}`
stored with 1000 bits are equal according to `operator==`, but they have
different buffers.

## Checking the proof

Install [elan](https://github.com/leanprover/elan), then run

    cd proofs
    lake build --wfail

There is no dependency beyond Lean itself.
