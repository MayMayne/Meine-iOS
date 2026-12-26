#!/usr/bin/env python3
"""
Meine Ironclad Shield — AES-256-GCM + RFC-1951 Deflate Encrypted Resource & String Vault Packer.

Packs proprietary ONNX/TTS runtime assets (`runner.html`, `vi_ipa_table.json`, `nano_meta.json`,
`nano_voices.json`, `ort.wasm.min.js`) and optional Release encrypted string table (`__strtab__`)
into a single authenticated binary vault (`MeineResources/OnnxRuntime/MeineCore.mpack`) with:
  - RFC 5869 HKDF-SHA256 key derivation matching Apple CryptoKit `HKDF<SHA256>`
  - AES-256-GCM authenticated encryption (nonce + ciphertext + 16B tag) with per-entry AAD
  - Hashed manifest entry keys (zero plaintext filenames in manifest)
  - 4-shard non-linear scrambled whitebox key emitter (`Meine/Core/MeineShieldVaultKey.swift`)
  - Zero third-party dependencies (auto-uses `cryptography` if installed, else verified pure-Python AES-256-GCM)
"""
import argparse
import hashlib
import hmac
import json
import os
import re
import struct
import subprocess
import sys
import tempfile
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ONNX_DIR = ROOT / "MeineResources" / "OnnxRuntime"
MPACK_PATH = ONNX_DIR / "MeineCore.mpack"
KEY_SWIFT_PATH = ROOT / "Meine" / "Core" / "MeineShieldVaultKey.swift"

MAGIC = b"MVK3"
VERSION = 1
HKDF_INFO = b"MVK3.AESGCM.256"

# Deterministic development master key (used ONLY for local Debug & XCTest;
# CI Release builds ALWAYS generate a brand-new os.urandom(32) key per build!)
DEV_MASTER_KEY = bytes.fromhex(
    "7f41e8c20b9564a3d12e8974f05c3b6a92e71408b5d3a6f14c802e79d4b3158e"
)
DEV_VAULT_SALT = bytes.fromhex("3a91c4e720f85b6d14a29e70c385f14b")


# ---------------------------------------------------------------------------
# Pure-Python AES-256-GCM (Zero-dependency fallback for macOS CI runners)
# ---------------------------------------------------------------------------

_SBOX = (
    0x63, 0x7C, 0x77, 0x7B, 0xF2, 0x6B, 0x6F, 0xC5, 0x30, 0x01, 0x67, 0x2B, 0xFE, 0xD7, 0xAB, 0x76,
    0xCA, 0x82, 0xC9, 0x7D, 0xFA, 0x59, 0x47, 0xF0, 0xAD, 0xD4, 0xA2, 0xAF, 0x9C, 0xA4, 0x72, 0xC0,
    0xB7, 0xFD, 0x93, 0x26, 0x36, 0x3F, 0xF7, 0xCC, 0x34, 0xA5, 0xE5, 0xF1, 0x71, 0xD8, 0x31, 0x15,
    0x04, 0xC7, 0x23, 0xC3, 0x18, 0x96, 0x05, 0x9A, 0x07, 0x12, 0x80, 0xE2, 0xEB, 0x27, 0xB2, 0x75,
    0x09, 0x83, 0x2C, 0x1A, 0x1B, 0x6E, 0x5A, 0xA0, 0x52, 0x3B, 0xD6, 0xB3, 0x29, 0xE3, 0x2F, 0x84,
    0x53, 0xD1, 0x00, 0xED, 0x20, 0xFC, 0xB1, 0x5B, 0x6A, 0xCB, 0xBE, 0x39, 0x4A, 0x4C, 0x58, 0xCF,
    0xD0, 0xEF, 0xAA, 0xFB, 0x43, 0x4D, 0x33, 0x85, 0x45, 0xF9, 0x02, 0x7F, 0x50, 0x3C, 0x9F, 0xA8,
    0x51, 0xA3, 0x40, 0x8F, 0x92, 0x9D, 0x38, 0xF5, 0xBC, 0xB6, 0xDA, 0x21, 0x10, 0xFF, 0xF3, 0xD2,
    0xCD, 0x0C, 0x13, 0xEC, 0x5F, 0x97, 0x44, 0x17, 0xC4, 0xA7, 0x7E, 0x3D, 0x64, 0x5D, 0x19, 0x73,
    0x60, 0x81, 0x4F, 0xDC, 0x22, 0x2A, 0x90, 0x88, 0x46, 0xEE, 0xB8, 0x14, 0xDE, 0x5E, 0x0B, 0xDB,
    0xE0, 0x32, 0x3A, 0x0A, 0x49, 0x06, 0x24, 0x5C, 0xC2, 0xD3, 0xAC, 0x62, 0x91, 0x95, 0xE4, 0x79,
    0xE7, 0xC8, 0x37, 0x6D, 0x8D, 0xD5, 0x4E, 0xA9, 0x6C, 0x56, 0xF4, 0xEA, 0x65, 0x7A, 0xAE, 0x08,
    0xBA, 0x78, 0x25, 0x2E, 0x1C, 0xA6, 0xB4, 0xC6, 0xE8, 0xDD, 0x74, 0x1F, 0x4B, 0xBD, 0x8B, 0x8A,
    0x70, 0x3E, 0xB5, 0x66, 0x48, 0x03, 0xF6, 0x0E, 0x61, 0x35, 0x57, 0xB9, 0x86, 0xC1, 0x1D, 0x9E,
    0xE1, 0xF8, 0x98, 0x11, 0x69, 0xD9, 0x8E, 0x94, 0x9B, 0x1E, 0x87, 0xE9, 0xCE, 0x55, 0x28, 0xDF,
    0x8C, 0xA1, 0x89, 0x0D, 0xBF, 0xE6, 0x42, 0x68, 0x41, 0x99, 0x2D, 0x0F, 0xB0, 0x54, 0xBB, 0x16,
)
_RCON = (0x00, 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40, 0x80, 0x1B, 0x36)
_XTIME = tuple(((i << 1) ^ 0x1B) & 0xFF if (i & 0x80) else (i << 1) for i in range(256))


def _aes256_expand_key(key: bytes) -> list[list[int]]:
    assert len(key) == 32
    words = [list(key[i : i + 4]) for i in range(0, 32, 4)]
    for i in range(8, 60):
        temp = words[i - 1][:]
        if i % 8 == 0:
            temp = [_SBOX[temp[1]] ^ _RCON[i // 8], _SBOX[temp[2]], _SBOX[temp[3]], _SBOX[temp[0]]]
        elif i % 8 == 4:
            temp = [_SBOX[b] for b in temp]
        prev = words[i - 8]
        words.append([prev[j] ^ temp[j] for j in range(4)])
    rks = []
    for r in range(15):
        rk = []
        for c in range(4):
            rk.extend(words[r * 4 + c])
        rks.append(rk)
    return rks


def _aes256_encrypt_block(block: bytes, rks: list[list[int]]) -> bytes:
    s = [block[i] ^ rks[0][i] for i in range(16)]
    sb = _SBOX
    xt = _XTIME
    for r in range(1, 14):
        # SubBytes + ShiftRows
        t0, t1, t2, t3 = sb[s[0]], sb[s[5]], sb[s[10]], sb[s[15]]
        t4, t5, t6, t7 = sb[s[4]], sb[s[9]], sb[s[14]], sb[s[3]]
        t8, t9, t10, t11 = sb[s[8]], sb[s[13]], sb[s[2]], sb[s[7]]
        t12, t13, t14, t15 = sb[s[12]], sb[s[1]], sb[s[6]], sb[s[11]]
        rk = rks[r]
        # MixColumns + AddRoundKey
        x = t0 ^ t1 ^ t2 ^ t3
        s[0] = t0 ^ x ^ xt[t0 ^ t1] ^ rk[0]
        s[1] = t1 ^ x ^ xt[t1 ^ t2] ^ rk[1]
        s[2] = t2 ^ x ^ xt[t2 ^ t3] ^ rk[2]
        s[3] = t3 ^ x ^ xt[t3 ^ t0] ^ rk[3]
        x = t4 ^ t5 ^ t6 ^ t7
        s[4] = t4 ^ x ^ xt[t4 ^ t5] ^ rk[4]
        s[5] = t5 ^ x ^ xt[t5 ^ t6] ^ rk[5]
        s[6] = t6 ^ x ^ xt[t6 ^ t7] ^ rk[6]
        s[7] = t7 ^ x ^ xt[t7 ^ t4] ^ rk[7]
        x = t8 ^ t9 ^ t10 ^ t11
        s[8] = t8 ^ x ^ xt[t8 ^ t9] ^ rk[8]
        s[9] = t9 ^ x ^ xt[t9 ^ t10] ^ rk[9]
        s[10] = t10 ^ x ^ xt[t10 ^ t11] ^ rk[10]
        s[11] = t11 ^ x ^ xt[t11 ^ t8] ^ rk[11]
        x = t12 ^ t13 ^ t14 ^ t15
        s[12] = t12 ^ x ^ xt[t12 ^ t13] ^ rk[12]
        s[13] = t13 ^ x ^ xt[t13 ^ t14] ^ rk[13]
        s[14] = t14 ^ x ^ xt[t14 ^ t15] ^ rk[14]
        s[15] = t15 ^ x ^ xt[t15 ^ t12] ^ rk[15]
    rk = rks[14]
    return bytes((
        sb[s[0]] ^ rk[0], sb[s[5]] ^ rk[1], sb[s[10]] ^ rk[2], sb[s[15]] ^ rk[3],
        sb[s[4]] ^ rk[4], sb[s[9]] ^ rk[5], sb[s[14]] ^ rk[6], sb[s[3]] ^ rk[7],
        sb[s[8]] ^ rk[8], sb[s[13]] ^ rk[9], sb[s[2]] ^ rk[10], sb[s[7]] ^ rk[11],
        sb[s[12]] ^ rk[12], sb[s[1]] ^ rk[13], sb[s[6]] ^ rk[14], sb[s[11]] ^ rk[15],
    ))


def _gf_mul(x: int, y: int) -> int:
    z = 0
    v = y
    for i in range(127, -1, -1):
        if (x >> i) & 1:
            z ^= v
        lsb = v & 1
        v >>= 1
        if lsb:
            v ^= 0xE1000000000000000000000000000000
    return z


def _ghash(h: int, aad: bytes, ct: bytes) -> int:
    y = 0
    for data in (aad, ct):
        for off in range(0, len(data), 16):
            blk = data[off : off + 16]
            if len(blk) < 16:
                blk += b"\x00" * (16 - len(blk))
            y = _gf_mul(y ^ int.from_bytes(blk, "big"), h)
    len_blk = ((len(aad) * 8) << 64) | (len(ct) * 8)
    return _gf_mul(y ^ len_blk, h)


def _pure_aes256_gcm_encrypt(key: bytes, nonce: bytes, plaintext: bytes, aad: bytes) -> bytes:
    assert len(key) == 32 and len(nonce) == 12
    rks = _aes256_expand_key(key)
    h = int.from_bytes(_aes256_encrypt_block(b"\x00" * 16, rks), "big")
    j0 = nonce + b"\x00\x00\x00\x01"
    s0 = int.from_bytes(_aes256_encrypt_block(j0, rks), "big")
    out = bytearray(len(plaintext))
    ctr = 2
    for off in range(0, len(plaintext), 16):
        ks = _aes256_encrypt_block(nonce + struct.pack(">I", ctr), rks)
        ctr = (ctr + 1) & 0xFFFFFFFF
        chunk = plaintext[off : off + 16]
        for i, b in enumerate(chunk):
            out[off + i] = b ^ ks[i]
    ct = bytes(out)
    tag = (s0 ^ _ghash(h, aad, ct)).to_bytes(16, "big")
    return nonce + ct + tag


def aes256_gcm_seal(key: bytes, nonce: bytes, plaintext: bytes, aad: bytes) -> bytes:
    """Returns Apple CryptoKit AES.GCM.SealedBox.combined format: 12B nonce + ciphertext + 16B tag."""
    try:
        from cryptography.hazmat.primitives.ciphers.aead import AESGCM
        return nonce + AESGCM(key).encrypt(nonce, plaintext, aad)
    except ImportError:
        return _pure_aes256_gcm_encrypt(key, nonce, plaintext, aad)


def hkdf_sha256_32(ikm: bytes, salt: bytes, info: bytes) -> bytes:
    prk = hmac.new(salt, ikm, hashlib.sha256).digest()
    return hmac.new(prk, info + b"\x01", hashlib.sha256).digest()


def raw_deflate(data: bytes) -> bytes:
    """RFC 1951 raw DEFLATE compatible with Apple NSData.decompressed(using: .zlib)."""
    co = zlib.compressobj(level=9, wbits=-15)
    return co.compress(data) + co.flush()


def entry_name_hash(name: str, vault_salt: bytes) -> str:
    return hashlib.sha256(vault_salt + b":" + name.encode("utf-8")).hexdigest()[:24]


def minify_runner_html(html_text: str) -> str:
    """Safely strips HTML/JS comments & excess indentation while verifying syntax via `node --check` if available."""
    m = re.search(r"(<script>)(.*?)(</script>)", html_text, re.S)
    if not m:
        return html_text
    js = m.group(2)

    # Lexer-safe JS comment stripper (preserves strings, template literals, and regex literals!)
    out = []
    i = 0
    n = len(js)
    prev_sig = ""
    regex_prev_tokens = set("(=,:[!&|?{};+-*/%~^<>")
    while i < n:
        ch = js[i]
        # Single / double / backtick string literals
        if ch in ("'", '"', "`"):
            quote = ch
            out.append(ch)
            i += 1
            while i < n:
                c = js[i]
                out.append(c)
                if c == "\\" and i + 1 < n:
                    out.append(js[i + 1])
                    i += 2
                    continue
                i += 1
                if c == quote:
                    break
            prev_sig = quote
            continue
        # Line comment //
        if ch == "/" and i + 1 < n and js[i + 1] == "/":
            i += 2
            while i < n and js[i] != "\n":
                i += 1
            continue
        # Block comment /* ... */
        if ch == "/" and i + 1 < n and js[i + 1] == "*":
            i += 2
            while i + 1 < n and not (js[i] == "*" and js[i + 1] == "/"):
                i += 1
            i += 2
            continue
        # Regex literal /.../flags
        if ch == "/" and (prev_sig == "" or prev_sig in regex_prev_tokens):
            out.append(ch)
            i += 1
            in_class = False
            while i < n:
                c = js[i]
                out.append(c)
                if c == "\\" and i + 1 < n:
                    out.append(js[i + 1])
                    i += 2
                    continue
                if c == "[":
                    in_class = True
                elif c == "]":
                    in_class = False
                elif c == "/" and not in_class:
                    i += 1
                    break
                i += 1
            prev_sig = "/"
            continue
        out.append(ch)
        if not ch.isspace():
            prev_sig = ch
        i += 1

    stripped_js = "\n".join(line.strip() for line in "".join(out).splitlines() if line.strip())
    candidate = html_text[: m.start(2)] + "\n" + stripped_js + "\n" + html_text[m.end(2) :]

    # Verify with node --check if node is installed
    try:
        test_js = stripped_js.replace("__MEINE_HEAVY_CORES__", "true")
        with tempfile.NamedTemporaryFile("w", suffix=".js", delete=False) as tf:
            tf.write(test_js)
            p = tf.name
        try:
            r = subprocess.run(["node", "--check", p], capture_output=True, text=True)
            if r.returncode != 0:
                print(f"[seal_meine_vault] WARNING: minified JS failed node --check ({r.stderr}); keeping unminified JS", file=sys.stderr)
                return html_text
        finally:
            os.unlink(p)
    except FileNotFoundError:
        pass
    return candidate


def emit_vault_key_swift(
    master_key: bytes,
    vault_digest_prefix: bytes,
    is_release_sealed: bool,
    string_count: int,
    out_path: Path,
) -> None:
    """Emits 4 non-linear scrambled 8-byte key shards (NEVER a contiguous 32-byte literal!)."""
    assert len(master_key) == 32 and len(vault_digest_prefix) == 8

    # Deterministic per-emission scramble masks derived from SHA-256 of master_key + salt
    mask_seed = hashlib.sha256(master_key + b"MEINE.SHARD.MASKS.V3").digest()
    masks = [struct.unpack("<Q", mask_seed[i * 8 : (i + 1) * 8])[0] for i in range(4)]
    shards = [struct.unpack("<Q", master_key[i * 8 : (i + 1) * 8])[0] for i in range(4)]

    # Non-linear rotate-left + XOR scrambling per shard
    rots = (13, 29, 43, 53)
    encoded_shards = []
    for idx in range(4):
        v = shards[idx] ^ masks[idx]
        r = rots[idx]
        v = ((v << r) | (v >> (64 - r))) & 0xFFFFFFFFFFFFFFFF
        encoded_shards.append(v)

    digest_u64 = struct.unpack("<Q", vault_digest_prefix)[0]
    digest_mask = masks[0] ^ masks[3] ^ 0xA5C3_5A3C_91E7_4B2D
    encoded_digest = digest_u64 ^ digest_mask

    swift = f"""// Auto-generated by scripts/seal_meine_vault.py — DO NOT EDIT MANUALLY.
import Foundation

/// Whitebox-split 256-bit vault key material (4 rotated & masked shards — zero contiguous key literal).
/// In CI Release builds this file is regenerated with a unique cryptographically random 256-bit build key.
enum MeineShieldVaultKeyMaterial {{
    static let isReleaseSealed: Bool = {"true" if is_release_sealed else "false"}
    static let sealedStringCount: Int = {string_count}

    @inline(never)
    static func reconstructMasterKey(binaryMix: UInt64, integrityPoison: UInt64) -> [UInt8] {{
        let m0: UInt64 = 0x{masks[0]:016X}
        let m1: UInt64 = 0x{masks[1]:016X}
        let m2: UInt64 = 0x{masks[2]:016X}
        let m3: UInt64 = 0x{masks[3]:016X}

        let e0: UInt64 = 0x{encoded_shards[0]:016X}
        let e1: UInt64 = 0x{encoded_shards[1]:016X}
        let e2: UInt64 = 0x{encoded_shards[2]:016X}
        let e3: UInt64 = 0x{encoded_shards[3]:016X}

        let s0 = ((e0 >> 13) | (e0 << 51)) ^ m0 ^ binaryMix ^ integrityPoison
        let s1 = ((e1 >> 29) | (e1 << 35)) ^ m1 ^ (integrityPoison &* 0x9E37_79B9_7F4A_7C15)
        let s2 = ((e2 >> 43) | (e2 << 21)) ^ m2 ^ (binaryMix &* 0x517C_C1B7_2722_0A95)
        let s3 = ((e3 >> 53) | (e3 << 11)) ^ m3 ^ binaryMix ^ integrityPoison

        var out = [UInt8]()
        out.reserveCapacity(32)
        for word in [s0, s1, s2, s3] {{
            var le = word.littleEndian
            withUnsafeBytes(of: &le) {{ out.append(contentsOf: $0) }}
        }}
        return out
    }}

    static func expectedVaultDigestPrefix() -> UInt64 {{
        let m: UInt64 = (0x{masks[0]:016X} ^ 0x{masks[3]:016X} ^ 0xA5C3_5A3C_91E7_4B2D)
        return 0x{encoded_digest:016X} ^ m
    }}
}}
"""
    out_path.write_text(swift, encoding="utf-8")


def pack_vault(
    master_key: bytes,
    vault_salt: bytes,
    extra_entries: dict[str, bytes] | None = None,
    minify_js: bool = False,
    deterministic_nonces: bool = False,
    is_release_sealed: bool = False,
    string_count: int = 0,
) -> Path:
    assets: dict[str, bytes] = {}
    asset_names = [
        "runner.html",
        "vi_ipa_table.json",
        "nano_meta.json",
        "nano_voices.json",
        "ort.wasm.min.js",
    ]
    for name in asset_names:
        p = ONNX_DIR / name
        if not p.is_file():
            raise FileNotFoundError(f"Missing required ONNX asset: {p}")
        raw = p.read_bytes()
        if name == "runner.html" and minify_js:
            raw = minify_runner_html(raw.decode("utf-8")).encode("utf-8")
        assets[name] = raw

    if extra_entries:
        for k, v in extra_entries.items():
            assets[k] = v

    aes_key = hkdf_sha256_32(master_key, vault_salt, HKDF_INFO)

    def next_nonce(tag: str) -> bytes:
        if deterministic_nonces:
            return hashlib.sha256(vault_salt + b":NONCE:" + tag.encode("utf-8")).digest()[:12]
        return os.urandom(12)

    manifest_items = []
    payload_blobs = bytearray()

    for name in sorted(assets.keys()):
        raw = assets[name]
        name_hash = entry_name_hash(name, vault_salt)
        compressed = raw_deflate(raw)
        aad = vault_salt + name_hash.encode("ascii")
        nonce = next_nonce(name)
        combined = aes256_gcm_seal(aes_key, nonce, compressed, aad)
        offset = len(payload_blobs)
        payload_blobs.extend(combined)
        manifest_items.append({
            "n": name_hash,
            "o": offset,
            "l": len(combined),
            "c": len(compressed),
            "u": len(raw),
            "h": hashlib.sha256(raw).hexdigest()[:16],
        })

    manifest_plain = json.dumps(manifest_items, separators=(",", ":")).encode("utf-8")
    manifest_comp = raw_deflate(manifest_plain)
    manifest_nonce = next_nonce("__manifest__")
    # Pre-compute manifest encrypted size = 12 (nonce) + len(manifest_comp) + 16 (GCM tag)
    manifest_cipher_len = 12 + len(manifest_comp) + 16
    header = MAGIC + struct.pack("<I", VERSION) + vault_salt + struct.pack("<II", len(manifest_items), manifest_cipher_len)
    assert len(header) == 32
    manifest_combined = aes256_gcm_seal(aes_key, manifest_nonce, manifest_comp, header)
    assert len(manifest_combined) == manifest_cipher_len

    final_bytes = header + manifest_combined + bytes(payload_blobs)
    MPACK_PATH.write_bytes(final_bytes)

    digest_prefix = hashlib.sha256(final_bytes).digest()[:8]
    emit_vault_key_swift(
        master_key=master_key,
        vault_digest_prefix=digest_prefix,
        is_release_sealed=is_release_sealed,
        string_count=string_count,
        out_path=KEY_SWIFT_PATH,
    )

    total_raw = sum(len(v) for v in assets.values())
    print(
        f"[seal_meine_vault] Sealed {len(assets)} entries "
        f"({total_raw / 1024:.1f} KB raw -> {len(final_bytes) / 1024:.1f} KB AES-256-GCM .mpack, "
        f"mode={'RELEASE-RANDOM' if is_release_sealed else 'DEV-DETERMINISTIC'})"
    )
    return MPACK_PATH


def run_self_test() -> None:
    """Verifies pure-Python AES-256-GCM matches NIST & cryptography.AESGCM bit-for-bit."""
    # NIST SP 800-38D Test Case 15 (256-bit key, 96-bit IV, 64-byte plaintext, empty AAD)
    key = bytes.fromhex("feffe9928665731c6d6a8f9467308308feffe9928665731c6d6a8f9467308308")
    iv = bytes.fromhex("cafebabefacedbaddecaf888")
    pt = bytes.fromhex(
        "d9313225f88406e5a55909c5aff5269a86a7a9531534f7da2e4c303d8a318a72"
        "1c3c0c95956809532fcf0e2449a6b525b16aedf5aa0de657ba637b391aafd255"
    )
    expected_ct = bytes.fromhex(
        "522dc1f099567d07f47f37a32a84427d643a8cdcbfe5c0c97598a2bd2555d1aa"
        "8cb08e48590dbb3da7b08b1056828838c5f61e6393ba7a0abcc9f662898015ad"
    )
    expected_tag = bytes.fromhex("b094dac5d93471bdec1a502270e3cc6c")
    pure = _pure_aes256_gcm_encrypt(key, iv, pt, b"")
    assert pure == iv + expected_ct + expected_tag, "NIST AES-256-GCM vector mismatch!"

    # Cross-check against cryptography.AESGCM with AAD on random sizes
    try:
        from cryptography.hazmat.primitives.ciphers.aead import AESGCM
        for sz in (0, 1, 15, 16, 17, 63, 64, 255, 1024):
            k = os.urandom(32)
            n = os.urandom(12)
            p = os.urandom(sz)
            a = os.urandom(sz % 37)
            c1 = n + AESGCM(k).encrypt(n, p, a)
            c2 = _pure_aes256_gcm_encrypt(k, n, p, a)
            assert c1 == c2, f"Mismatch at size {sz}"
        print("[seal_meine_vault] Self-test PASSED (NIST vector + 9 random AAD parity checks vs OpenSSL/cryptography)")
    except ImportError:
        print("[seal_meine_vault] Self-test PASSED (NIST vector)")


def main() -> None:
    parser = argparse.ArgumentParser(description="Pack MeineCore.mpack encrypted resource vault")
    parser.add_argument("--random-key", action="store_true", help="Generate fresh random 256-bit Release key")
    parser.add_argument("--minify-js", action="store_true", help="Minify inline JS inside runner.html")
    parser.add_argument("--self-test", action="store_true", help="Run AES-256-GCM cryptographic parity self-test")
    args = parser.parse_args()

    if args.self_test:
        run_self_test()
        return

    if args.random_key:
        pack_vault(
            master_key=os.urandom(32),
            vault_salt=os.urandom(16),
            minify_js=args.minify_js,
            deterministic_nonces=False,
            is_release_sealed=True,
            string_count=0,
        )
    else:
        pack_vault(
            master_key=DEV_MASTER_KEY,
            vault_salt=DEV_VAULT_SALT,
            minify_js=args.minify_js,
            deterministic_nonces=True,
            is_release_sealed=False,
            string_count=0,
        )


if __name__ == "__main__":
    main()
