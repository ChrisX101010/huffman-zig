# huffman-zig

A Huffman text compressor written from scratch in [Zig](https://ziglang.org) (0.16). It builds an optimal prefix-free code for a piece of text, encodes it, decodes it back, and compares the result against the Shannon entropy — the theoretical lower bound on lossless compression.

## Run

Requires Zig 0.16 or newer.

```sh
zig run huffman.zig
```

## Example output

```
compressed: 632 bits (4.42 bits/char)
entropy:    4.37 bits/char  <- theoretical lower bound
size:       55.2% of the original
round-trip: OK - decoded exactly matches the original
```

The compressed size lands within about 0.05 bits/char of the entropy floor — which is exactly what Huffman coding is supposed to do.

## How it works

1. Count how often each character appears.
2. Build a Huffman tree by repeatedly merging the two lowest-frequency nodes, so frequent characters end up near the root (short codes) and rare ones end up deep (long codes).
3. Walk the tree to assign each character a prefix-free bit-string.
4. Encode the text, then decode it by walking the tree one bit at a time, and verify the round-trip is exact.
5. Compute the Shannon entropy (−Σ p·log₂ p) and compare the achieved bits/char against it.

No external libraries — fixed-size buffers, no allocator.

## Background

This is the "compression equals prediction" idea from information theory: common symbols carry less information and deserve fewer bits, and no lossless scheme can beat the entropy on average. Huffman coding gets within one bit of that bound.

## License

MIT
