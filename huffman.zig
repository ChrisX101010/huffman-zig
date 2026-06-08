//! Huffman text compressor in Zig.
//!
//! This realizes the ideas from the 3Blue1Brown information-theory video:
//!   - count how often each character appears,
//!   - build a prefix-free (Huffman) code where common characters get SHORT
//!     codes and rare ones get long codes,
//!   - the resulting bits-per-character lands just above the Shannon entropy,
//!     which is the theoretical lower bound on lossless compression.
//!
//! It encodes a sample string, prints the code table and stats, then decodes
//! the bits back and checks the round-trip is exact.
//!
//! Run with:  zig run huffman.zig
//!
//! Note: the sample must contain at least two distinct characters (a real
//! single-symbol input is a trivial edge case we skip here).

const std = @import("std");

const Node = struct {
    freq: usize,
    byte: u8 = 0,
    left: i32 = -1, // index into `nodes`, or -1 for none
    right: i32 = -1,
    used: bool = false, // already merged into a parent?
    is_leaf: bool = false,
};

pub fn main() void {
    const sample =
        "the quick brown fox jumps over the lazy dog. " ++
        "the dog was not amused, but the fox kept jumping. " ++
        "huffman coding gives common letters short codes.";

    // 1. Count byte frequencies.
    var freq = [_]usize{0} ** 256;
    for (sample) |c| freq[c] += 1;

    // 2. One leaf node per character that actually appears.
    var nodes: [512]Node = undefined;
    var n: usize = 0;
    for (freq, 0..) |f, b| {
        if (f > 0) {
            nodes[n] = .{ .freq = f, .byte = @intCast(b), .is_leaf = true };
            n += 1;
        }
    }
    const leaf_count = n;

    // 3. Build the tree: repeatedly merge the two lowest-frequency nodes.
    var active = leaf_count;
    while (active > 1) {
        var min1: i32 = -1;
        var min2: i32 = -1;
        var i: usize = 0;
        while (i < n) : (i += 1) {
            if (nodes[i].used) continue;
            if (min1 == -1 or nodes[i].freq < nodes[@intCast(min1)].freq) {
                min2 = min1;
                min1 = @intCast(i);
            } else if (min2 == -1 or nodes[i].freq < nodes[@intCast(min2)].freq) {
                min2 = @intCast(i);
            }
        }
        nodes[@intCast(min1)].used = true;
        nodes[@intCast(min2)].used = true;
        nodes[n] = .{
            .freq = nodes[@intCast(min1)].freq + nodes[@intCast(min2)].freq,
            .left = min1,
            .right = min2,
        };
        n += 1;
        active -= 1; // merged two, added one
    }
    const root: i32 = @intCast(n - 1);

    // 4. Walk the tree to assign a bit-string to each leaf.
    var code_len = [_]u8{0} ** 256;
    var code_bits: [256][64]u8 = undefined; // up to 64 bits each (0/1 values)
    var path: [64]u8 = undefined;
    assignCodes(&nodes, root, &path, 0, &code_len, &code_bits);

    // 5. Print the code table.
    std.debug.print("\nHuffman code table (common chars get shorter codes):\n", .{});
    var total_bits: usize = 0;
    var b: usize = 0;
    while (b < 256) : (b += 1) {
        if (freq[b] == 0) continue;
        const ch: u8 = @intCast(b);
        const shown: u8 = if (ch == ' ') '_' else ch;
        std.debug.print("  '{c}' x{d}\t", .{ shown, freq[b] });
        var k: u8 = 0;
        while (k < code_len[b]) : (k += 1) std.debug.print("{d}", .{code_bits[b][k]});
        std.debug.print("\n", .{});
        total_bits += freq[b] * code_len[b];
    }

    // 6. Encode the sample into a buffer of bits.
    var bits: [1 << 16]u8 = undefined;
    var nbits: usize = 0;
    for (sample) |c| {
        var k: u8 = 0;
        while (k < code_len[c]) : (k += 1) {
            bits[nbits] = code_bits[c][k];
            nbits += 1;
        }
    }

    // 7. Decode by walking the tree one bit at a time, and verify round-trip.
    var decoded: [1 << 14]u8 = undefined;
    var dn: usize = 0;
    var cur: i32 = root;
    var p: usize = 0;
    while (p < nbits) : (p += 1) {
        cur = if (bits[p] == 0) nodes[@intCast(cur)].left else nodes[@intCast(cur)].right;
        if (nodes[@intCast(cur)].is_leaf) {
            decoded[dn] = nodes[@intCast(cur)].byte;
            dn += 1;
            cur = root;
        }
    }
    const ok = std.mem.eql(u8, sample, decoded[0..dn]);

    // 8. Stats: original vs compressed vs the entropy lower bound.
    const total: f64 = @floatFromInt(sample.len);
    var entropy: f64 = 0.0;
    var bb: usize = 0;
    while (bb < 256) : (bb += 1) {
        if (freq[bb] == 0) continue;
        const pf: f64 = @as(f64, @floatFromInt(freq[bb])) / total;
        entropy -= pf * std.math.log2(pf);
    }
    const orig_bits = sample.len * 8;
    const comp_per_char = @as(f64, @floatFromInt(total_bits)) / total;
    const ratio = 100.0 * @as(f64, @floatFromInt(total_bits)) / @as(f64, @floatFromInt(orig_bits));

    std.debug.print("\noriginal:   {d} bits ({d} bytes at 8 bits/char)\n", .{ orig_bits, sample.len });
    std.debug.print("compressed: {d} bits ({d:.2} bits/char)\n", .{ total_bits, comp_per_char });
    std.debug.print("entropy:    {d:.2} bits/char  <- theoretical lower bound\n", .{entropy});
    std.debug.print("size:       {d:.1}% of the original\n", .{ratio});
    std.debug.print("round-trip: {s}\n\n", .{if (ok) "OK - decoded exactly matches the original" else "FAILED"});
}

/// Recursively assign codes: left edge = 0, right edge = 1.
fn assignCodes(
    nodes: *[512]Node,
    idx: i32,
    path: *[64]u8,
    depth: u8,
    code_len: *[256]u8,
    code_bits: *[256][64]u8,
) void {
    const node = nodes[@intCast(idx)];
    if (node.is_leaf) {
        const d: u8 = if (depth == 0) 1 else depth; // guard the trivial 1-leaf case
        code_len[node.byte] = d;
        var k: u8 = 0;
        while (k < depth) : (k += 1) code_bits[node.byte][k] = path[k];
        if (depth == 0) code_bits[node.byte][0] = 0;
        return;
    }
    path[depth] = 0;
    assignCodes(nodes, node.left, path, depth + 1, code_len, code_bits);
    path[depth] = 1;
    assignCodes(nodes, node.right, path, depth + 1, code_len, code_bits);
}
