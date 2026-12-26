#!/usr/bin/env python3
"""
Meine Ironclad Shield — Release-Only Source, String, Symbol & Metal Hardening Pipeline.

Designed to run in CI strictly AFTER `xcodebuild test` passes on clean readable sources
and strictly BEFORE `xcodebuild archive -configuration Release`:
  1. Lexer-safe Swift string encryption: extracts sensitive URLs, scraper domains, AI prompts,
     embedded JS snippets, HTTP auth/header templates, and model filenames across `Meine/` into
     binary `__strtab__` and rewrites each callsite to `_MSV.s(id)`.
  2. Fresh per-build 256-bit AES-256-GCM vault sealing: minifies `runner.html` (verified by
     `node --check`), encrypts all 5 ONNX/TTS runtime assets + `__strtab__` into `MeineCore.mpack`
     using `os.urandom(32)`, and emits scrambled 4-shard whitebox key material.
  3. Collision-free internal engine & security symbol obfuscation: renames ~100+ verified
     non-Codable, non-@objc, non-shared top-level engine/vault/translator classes to freshly
     randomized per-build opaque identifiers (including `_MSV` itself!).
  4. Metal shader source comment/whitespace stripping before Metal toolchain compilation.
"""
import argparse
import glob
import os
import re
import secrets
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))
import seal_meine_vault as smv  # noqa: E402


# ---------------------------------------------------------------------------
# 1. Lexer-Safe Swift String Parser & Sensitive Literal Encryptor
# ---------------------------------------------------------------------------

SENSITIVE_DOMAIN_OR_TOKEN_RX = re.compile(
    r"(?:"
    r"https?://|wss?://|meine-localai://"
    r"|ophim|kkphim|nguonc|hentaiz|hentaihaven|e-hentai|ehgt\.org|exhentai"
    r"|zingmp3|nhaccuatui|soundcloud|spotify|scdn\.co|nettruyen|truyenqq"
    r"|metruyen|tangthuvien|huggingface\.co|github\.com|githubusercontent"
    r"|googleapis\.com|api\.openai\.com|anthropic\.com|deepl\.com|elevenlabs"
    r"|mypikpak|pikpak|alipan|lrclib|musixmatch|streamfree|webox|minotruyen"
    r"|hhpanda|yanhh3d|api\.x\.ai|deepseek|groq|openrouter|dashscope|moonshot"
    r"|generativelanguage|cloudcode-pa|copilot_internal|speech\.microsoft\.com"
    r"|translate\.google|itunes\.apple\.com|m3u8"
    r"|vector_estimator\.onnx|text_encoder\.onnx|speech_decoder\.onnx|\.onnx\b"
    r"|vi_ipa_table\.json|nano_meta\.json|nano_voices\.json|ort\.wasm\.min\.js|runner\.html|vieneu_voice\.json"
    r"|Mozilla/5\.0|Bearer\s|x-api-key|client_secret|sk-ant-|oauth2|X-Requested-With|Sec-Fetch-|CF-Connecting-IP"
    r"|document\.querySelector|window\.__|JSON\.stringify|XMLHttpRequest|getElementsBy|MutationObserver"
    r"|document\.createElement|webkit\.messageHandlers|webpackChunk"
    r")",
    re.I,
)

SENSITIVE_PROMPT_RX = re.compile(
    r"(?:Transcribe|JSON array|biên dịch|dịch sang tiếng Việt|speech bubble|manga|system prompt"
    r"|You are a|Translate the following|Hán Việt|subtitles|sound effects|dialogue bubble"
    r"|translation context|chapter summary|Preserve speaker|accurate Vietnamese)",
    re.I,
)

# Preceding code patterns where Swift requires a compile-time literal, LocalizedStringKey, StaticString, or Asset name
UNSAFE_BEFORE_RX = re.compile(
    r"(?:"
    r"@(?:available|objc|AppStorage|SceneStorage|Query|Test|MainActor|Published|State|Environment)\s*\([^)]*$"
    r"|#(?:available|selector|file|filePath|warning|error|Predicate|Preview)\s*\(?[^)]*$"
    r"|\b(?:fatalError|preconditionFailure|assertionFailure|assert|precondition|os_log|Logger"
    r"|NSLocalizedString|LocalizedStringKey|Text|Label|Button|NavigationLink|Section|Toggle|Link"
    r"|Image|Font\.custom|UIFont|UIImage|Selector|NSClassFromString|Notification\.Name)\s*\(\s*(?:[a-zA-Z_][a-zA-Z0-9_]*\s*:\s*)?$"
    r"|\bimport\s+$"
    r")"
)


def _decode_swift_escapes(raw_body: str, hash_count: int) -> tuple[str | None, bool]:
    """
    Decodes Swift string escapes. Returns `(decoded_text, has_interpolation)`.
    If unrecognized/complex escape is found, returns `(None, True)` so caller safely skips it.
    """
    if hash_count > 0:
        esc_prefix = "\\" + ("#" * hash_count)
        if (esc_prefix + "(") in raw_body:
            return None, True
        if esc_prefix not in raw_body:
            return raw_body, False
        # Decode raw-string escapes with hash prefix
        out = []
        i = 0
        n = len(raw_body)
        plen = len(esc_prefix)
        while i < n:
            if raw_body.startswith(esc_prefix, i) and i + plen < n:
                nxt = raw_body[i + plen]
                if nxt == "(":
                    return None, True
                simple = {"n": "\n", "r": "\r", "t": "\t", "0": "\0", "\\": "\\", '"': '"', "'": "'"}
                if nxt in simple:
                    out.append(simple[nxt])
                    i += plen + 1
                    continue
                if nxt == "u" and i + plen + 1 < n and raw_body[i + plen + 1] == "{":
                    end_brace = raw_body.find("}", i + plen + 2)
                    if end_brace == -1:
                        return None, True
                    cp = int(raw_body[i + plen + 2 : end_brace], 16)
                    out.append(chr(cp))
                    i = end_brace + 1
                    continue
                return None, True
            out.append(raw_body[i])
            i += 1
        return "".join(out), False

    # Standard Swift string literal
    out = []
    i = 0
    n = len(raw_body)
    while i < n:
        ch = raw_body[i]
        if ch != "\\":
            out.append(ch)
            i += 1
            continue
        if i + 1 >= n:
            return None, True
        nxt = raw_body[i + 1]
        if nxt == "(":
            return None, True
        simple = {"n": "\n", "r": "\r", "t": "\t", "0": "\0", "\\": "\\", '"': '"', "'": "'"}
        if nxt in simple:
            out.append(simple[nxt])
            i += 2
            continue
        if nxt == "u" and i + 2 < n and raw_body[i + 2] == "{":
            end_brace = raw_body.find("}", i + 3)
            if end_brace == -1:
                return None, True
            cp = int(raw_body[i + 3 : end_brace], 16)
            out.append(chr(cp))
            i = end_brace + 1
            continue
        return None, True
    return "".join(out), False


def _decode_swift_multiline(raw_body: str, hash_count: int) -> tuple[str | None, bool]:
    """Applies Swift's multiline closing-delimiter indentation stripping + line continuation + escape decoding."""
    if not raw_body.startswith("\n"):
        return None, True
    last_nl = raw_body.rfind("\n")
    if last_nl <= 0:
        return None, True
    closing_indent = raw_body[last_nl + 1 :]
    if any(c not in (" ", "\t") for c in closing_indent):
        return None, True
    inner = raw_body[1:last_nl]
    lines = inner.split("\n")
    stripped_lines = []
    for ln in lines:
        if ln == "" or ln.strip() == "":
            stripped_lines.append("")
        elif ln.startswith(closing_indent):
            stripped_lines.append(ln[len(closing_indent) :])
        else:
            return None, True

    # Handle Swift trailing backslash line continuation (only for hash_count == 0 or matching hashes)
    cont_suffix = "\\" + ("#" * hash_count)
    joined_parts = []
    for idx, ln in enumerate(stripped_lines):
        if ln.rstrip(" \t").endswith(cont_suffix):
            # Safely skip complex multiline line continuations to avoid subtle mismatch
            return None, True
        joined_parts.append(ln)
    body = "\n".join(joined_parts)
    return _decode_swift_escapes(body, hash_count)


def _is_sensitive_literal(decoded: str) -> bool:
    if len(decoded) < 6:
        return False
    if SENSITIVE_DOMAIN_OR_TOKEN_RX.search(decoded):
        return True
    if len(decoded) >= 28 and SENSITIVE_PROMPT_RX.search(decoded):
        return True
    return False


def _is_safe_string_context(src: str, lit_start: int, lit_end: int) -> bool:
    line_start = src.rfind("\n", 0, lit_start) + 1
    before_on_line = src[line_start:lit_start]
    stripped_line = before_on_line.lstrip()

    # Never rewrite #if / import directives
    if stripped_line.startswith(("import ", "#if ", "#elseif ", "#warning", "#error")):
        return False
    # For `case ...` lines:
    # - Skip enum raw values (`case foo = "..."`) and switch match patterns (`case "...":`) where `:` has NOT appeared yet
    # - ALLOW switch case bodies AFTER `:` (e.g. `case .openAI: return "https://..."`)!
    if re.search(r"\bcase\b", before_on_line):
        # Only allow rewriting AFTER the switch case's top-level `:` (depth 0),
        # never inside enum raw values (`case a = "..."`) or patterns (`case .x(k: "..."):`)!
        last_case_pos = before_on_line.rfind("case")
        tail = before_on_line[last_case_pos:]
        depth = 0
        seen_top_colon = False
        for ch in tail:
            if ch in "([":
                depth += 1
            elif ch in ")]":
                depth = max(0, depth - 1)
            elif ch == ":" and depth == 0:
                seen_top_colon = True
                break
        if not seen_top_colon:
            return False

    # Never rewrite inside attributes or StaticString/LocalizedStringKey/Asset constructors
    window = src[max(0, lit_start - 140) : lit_start]
    if UNSAFE_BEFORE_RX.search(window):
        return False

    # Never rewrite StaticString casts or explicit NSString / [NSString] typed literals
    after_slice = src[lit_end : min(len(src), lit_end + 32)].lstrip()
    if after_slice.startswith("as StaticString"):
        return False
    ns_window = src[max(0, lit_start - 300) : lit_start]
    if re.search(r":\s*\[?\s*NSString\s*\]?\s*=\s*(?:\[[^\]]*)?$", ns_window):
        return False

    return True


def encrypt_strings_in_swift_source(
    src: str,
    string_to_id: dict[str, int],
    string_list: list[str],
) -> tuple[str, int]:
    """Single-pass Swift lexer rewriting eligible sensitive string literals to `_MSV.s(id)`."""
    out = []
    i = 0
    n = len(src)
    replaced = 0

    while i < n:
        ch = src[i]

        # 1. Line comment //
        if ch == "/" and i + 1 < n and src[i + 1] == "/":
            end = src.find("\n", i + 2)
            if end == -1:
                out.append(src[i:])
                break
            out.append(src[i : end + 1])
            i = end + 1
            continue

        # 2. Nested block comment /* ... */
        if ch == "/" and i + 1 < n and src[i + 1] == "*":
            depth = 1
            j = i + 2
            while j + 1 < n and depth > 0:
                if src[j] == "/" and src[j + 1] == "*":
                    depth += 1
                    j += 2
                elif src[j] == "*" and src[j + 1] == "/":
                    depth -= 1
                    j += 2
                else:
                    j += 1
            out.append(src[i:j])
            i = j
            continue

        # 3. String literal (optional leading #...#)
        hash_count = 0
        if ch == "#":
            j = i
            while j < n and src[j] == "#":
                j += 1
            if j < n and src[j] == '"':
                hash_count = j - i
            else:
                out.append(src[i:j])
                i = j
                continue

        if (hash_count > 0) or ch == '"':
            lit_start = i
            q_start = i + hash_count
            is_multiline = src.startswith('"""', q_start)

            if is_multiline:
                body_start = q_start + 3
                close_delim = '"""' + ("#" * hash_count)
                # Scan until unescaped close_delim
                j = body_start
                found_end = -1
                esc_prefix = "\\" + ("#" * hash_count)
                while j < n:
                    if src.startswith(esc_prefix, j):
                        j += len(esc_prefix) + 1
                        continue
                    if src.startswith(close_delim, j):
                        found_end = j
                        break
                    j += 1
                if found_end == -1:
                    out.append(src[lit_start:])
                    break
                lit_end = found_end + len(close_delim)
                raw_body = src[body_start:found_end]
                decoded, has_interp = _decode_swift_multiline(raw_body, hash_count)
            else:
                body_start = q_start + 1
                close_delim = '"' + ("#" * hash_count)
                j = body_start
                found_end = -1
                esc_prefix = "\\" + ("#" * hash_count)
                while j < n:
                    if src[j] == "\n":
                        break
                    if src.startswith(esc_prefix, j):
                        j += len(esc_prefix) + 1
                        continue
                    if src.startswith(close_delim, j):
                        found_end = j
                        break
                    j += 1
                if found_end == -1:
                    out.append(src[lit_start : lit_start + 1])
                    i = lit_start + 1
                    continue
                lit_end = found_end + len(close_delim)
                raw_body = src[body_start:found_end]
                decoded, has_interp = _decode_swift_escapes(raw_body, hash_count)

            if (
                not has_interp
                and decoded is not None
                and _is_sensitive_literal(decoded)
                and _is_safe_string_context(src, lit_start, lit_end)
            ):
                sid = string_to_id.get(decoded)
                if sid is None:
                    sid = len(string_list)
                    string_to_id[decoded] = sid
                    string_list.append(decoded)
                out.append(f"_MSV.s({sid})")
                replaced += 1
            else:
                out.append(src[lit_start:lit_end])
            i = lit_end
            continue

        out.append(ch)
        i += 1

    return "".join(out), replaced


def pack_string_table(strings: list[str]) -> bytes:
    buf = bytearray()
    buf.extend(struct.pack("<I", len(strings)))
    for s in strings:
        raw = s.encode("utf-8")
        buf.extend(struct.pack("<I", len(raw)))
        buf.extend(raw)
    return bytes(buf)


# ---------------------------------------------------------------------------
# 2. Collision-Free Lexer-Safe Internal Engine & Security Symbol Obfuscator
# ---------------------------------------------------------------------------

def discover_safe_engine_symbols(meine_dir: Path, root_dir: Path) -> list[str]:
    swift_files = sorted(meine_dir.rglob("*.swift"))
    all_src = {f: f.read_text(encoding="utf-8") for f in swift_files}
    combined = "\n".join(all_src.values())

    shared_texts = []
    for folder in ("MeineShared", "MeineWidgets", "MeineShareExtension"):
        d = root_dir / folder
        if d.is_dir():
            for sf in d.rglob("*.swift"):
                shared_texts.append(sf.read_text(encoding="utf-8"))
    info_plist = meine_dir / "Info.plist"
    if info_plist.is_file():
        shared_texts.append(info_plist.read_text(encoding="utf-8", errors="ignore"))
    shared_blob = "\n".join(shared_texts)

    decl_rx = re.compile(
        r"^(?:(?:final|private|fileprivate|internal|public|nonisolated)\s+)*"
        r"(?:class|struct|enum|actor)\s+([A-Z][A-Za-z0-9_]+)\b(.*)",
        re.M,
    )
    counts: dict[str, int] = {}
    meta: dict[str, tuple[Path, str]] = {}
    for f, txt in all_src.items():
        for m in decl_rx.finditer(txt):
            name, rest = m.group(1), m.group(2)
            counts[name] = counts.get(name, 0) + 1
            meta[name] = (f, rest)

    dot_tokens = set(re.findall(r"\.([A-Z][A-Za-z0-9_]+)\b", combined))
    param_labels = set(re.findall(r"[(,]\s*([A-Z][A-Za-z0-9_]+)\s*:", combined))
    quoted_blob = "\n".join(re.findall(r'"[^"\n]*"', combined))

    suffixes = (
        "Engine", "Vault", "Hardening", "Shield", "Translator", "Coordinator",
        "Driver", "Loader", "Clusterer", "AdBlocker", "Proxy", "Harvester",
        "Extractor", "Parser", "Resolver", "Scanner", "Client", "Bridge",
        "Handler", "Middleware", "Catalog", "Grouper", "Store", "Material",
        "Manager", "AuditReport",
    )

    safe: list[str] = []
    for name, (f, rest) in sorted(meta.items()):
        if counts[name] != 1:
            continue
        if not any(name.endswith(k) for k in suffixes):
            continue
        if len(name) < 12:
            continue
        if name in shared_blob or name in dot_tokens or name in param_labels or name in quoted_blob:
            continue
        if any(b in rest for b in ("Codable", "Decodable", "Encodable", "View", "Error", "AppIntent")):
            continue
        src = all_src[f]
        idx = src.find(f" {name}")
        prev = src[max(0, idx - 80) : idx]
        if "@objc" in prev:
            continue
        safe.append(name)

    # Also obfuscate `_MSV` (the Release string table resolver type itself!)
    if "_MSV" in combined and "_MSV" not in shared_blob:
        safe.append("_MSV")

    return safe


def obfuscate_identifiers_in_swift(src: str, rename_map: dict[str, str], ident_rx: re.Pattern) -> tuple[str, int]:
    """Rewrites exact identifier tokens strictly outside comments and string literals."""
    out = []
    i = 0
    n = len(src)
    hits = 0

    def flush_code_segment(seg: str) -> str:
        nonlocal hits
        def repl(m: re.Match) -> str:
            nonlocal hits
            hits += 1
            return rename_map[m.group(0)]
        return ident_rx.sub(repl, seg)

    code_start = 0
    while i < n:
        ch = src[i]
        # Line comment
        if ch == "/" and i + 1 < n and src[i + 1] == "/":
            out.append(flush_code_segment(src[code_start:i]))
            end = src.find("\n", i + 2)
            if end == -1:
                out.append(src[i:])
                return "".join(out), hits
            out.append(src[i : end + 1])
            i = end + 1
            code_start = i
            continue

        # Nested block comment
        if ch == "/" and i + 1 < n and src[i + 1] == "*":
            out.append(flush_code_segment(src[code_start:i]))
            depth = 1
            j = i + 2
            while j + 1 < n and depth > 0:
                if src[j] == "/" and src[j + 1] == "*":
                    depth += 1
                    j += 2
                elif src[j] == "*" and src[j + 1] == "/":
                    depth -= 1
                    j += 2
                else:
                    j += 1
            out.append(src[i:j])
            i = j
            code_start = i
            continue

        # String literal (with optional #...# raw delimiters)
        hash_count = 0
        if ch == "#":
            j = i
            while j < n and src[j] == "#":
                j += 1
            if j < n and src[j] == '"':
                hash_count = j - i
            else:
                i = j
                continue

        if (hash_count > 0) or ch == '"':
            out.append(flush_code_segment(src[code_start:i]))
            q_start = i + hash_count
            is_multiline = src.startswith('"""', q_start)
            esc_prefix = "\\" + ("#" * hash_count)
            if is_multiline:
                close_delim = '"""' + ("#" * hash_count)
                j = q_start + 3
                while j < n:
                    if src.startswith(esc_prefix, j):
                        j += len(esc_prefix) + 1
                        continue
                    if src.startswith(close_delim, j):
                        j += len(close_delim)
                        break
                    j += 1
            else:
                close_delim = '"' + ("#" * hash_count)
                j = q_start + 1
                while j < n:
                    if src[j] == "\n":
                        break
                    if src.startswith(esc_prefix, j):
                        j += len(esc_prefix) + 1
                        continue
                    if src.startswith(close_delim, j):
                        j += len(close_delim)
                        break
                    j += 1
            # NOTE: Interpolations inside strings may reference renamed types!
            # Rewrite inside `\(` ... `)` if any renamed type appears there
            lit_text = src[i:j]
            if (esc_prefix + "(") in lit_text:
                lit_text = _rewrite_interpolations(lit_text, esc_prefix, rename_map, ident_rx)
            out.append(lit_text)
            i = j
            code_start = i
            continue

        i += 1

    out.append(flush_code_segment(src[code_start:]))
    return "".join(out), hits


def _rewrite_interpolations(lit: str, esc_prefix: str, rename_map: dict[str, str], ident_rx: re.Pattern) -> str:
    marker = esc_prefix + "("
    out = []
    i = 0
    n = len(lit)
    while i < n:
        pos = lit.find(marker, i)
        if pos == -1:
            out.append(lit[i:])
            break
        out.append(lit[i : pos + len(marker)])
        # Find balanced closing paren (respecting nested strings inside interpolation)
        j = pos + len(marker)
        depth = 1
        in_str = False
        while j < n and depth > 0:
            c = lit[j]
            if in_str:
                if c == "\\" and j + 1 < n:
                    j += 2
                    continue
                if c == '"':
                    in_str = False
            else:
                if c == '"':
                    in_str = True
                elif c == "(":
                    depth += 1
                elif c == ")":
                    depth -= 1
                    if depth == 0:
                        break
            j += 1
        expr = lit[pos + len(marker) : j]
        rewritten_expr, _ = obfuscate_identifiers_in_swift(expr, rename_map, ident_rx)
        out.append(rewritten_expr)
        if j < n:
            out.append(")")
            i = j + 1
        else:
            i = j
    return "".join(out)


# ---------------------------------------------------------------------------
# 3. Metal Shader Comment & Whitespace Stripper
# ---------------------------------------------------------------------------

def strip_metal_comments(metal_src: str) -> str:
    out = []
    i = 0
    n = len(metal_src)
    while i < n:
        ch = metal_src[i]
        if ch == '"':
            j = i + 1
            while j < n:
                if metal_src[j] == "\\" and j + 1 < n:
                    j += 2
                    continue
                if metal_src[j] == '"':
                    j += 1
                    break
                j += 1
            out.append(metal_src[i:j])
            i = j
            continue
        if ch == "/" and i + 1 < n and metal_src[i + 1] == "/":
            end = metal_src.find("\n", i + 2)
            if end == -1:
                break
            out.append("\n")
            i = end + 1
            continue
        if ch == "/" and i + 1 < n and metal_src[i + 1] == "*":
            end = metal_src.find("*/", i + 2)
            if end == -1:
                break
            i = end + 2
            continue
        out.append(ch)
        i += 1
    return "\n".join(ln.rstrip() for ln in "".join(out).splitlines() if ln.strip()) + "\n"


# ---------------------------------------------------------------------------
# Main Release Hardening Orchestrator
# ---------------------------------------------------------------------------

def harden_workspace(root_dir: Path, skip_symbols: bool = False) -> None:
    meine_dir = root_dir / "Meine"
    assert meine_dir.is_dir(), f"Missing {meine_dir}"

    # Configure seal_meine_vault paths to target `root_dir` (allows dry-run testing on /tmp copies!)
    smv.ROOT = root_dir
    smv.ONNX_DIR = root_dir / "MeineResources" / "OnnxRuntime"
    smv.MPACK_PATH = smv.ONNX_DIR / "MeineCore.mpack"
    smv.KEY_SWIFT_PATH = root_dir / "Meine" / "Core" / "MeineShieldVaultKey.swift"

    # STEP 1: Encrypt sensitive Swift string literals across Meine/ -> `_MSV.s(id)`
    string_to_id: dict[str, int] = {}
    string_list: list[str] = []
    skip_files = {
        (meine_dir / "Core" / "MeineSecurityHardening.swift").resolve(),
        (meine_dir / "Core" / "MeineShieldVaultKey.swift").resolve(),
    }
    total_str_replacements = 0
    touched_files = 0

    for sf in sorted(meine_dir.rglob("*.swift")):
        if sf.resolve() in skip_files:
            continue
        orig = sf.read_text(encoding="utf-8")
        new_txt, count = encrypt_strings_in_swift_source(orig, string_to_id, string_list)
        if count > 0:
            sf.write_text(new_txt, encoding="utf-8")
            total_str_replacements += count
            touched_files += 1

    strtab_bytes = pack_string_table(string_list)
    print(
        f"[harden_release] Step 1 (String Encryption): {total_str_replacements} callsites "
        f"({len(string_list)} unique sensitive strings -> {len(strtab_bytes)/1024:.1f} KB) across {touched_files} Swift files"
    )

    # STEP 2: Re-seal MeineCore.mpack with fresh random 256-bit key + minified runner.html + `__strtab__`
    smv.pack_vault(
        master_key=os.urandom(32),
        vault_salt=os.urandom(16),
        extra_entries={"__strtab__": strtab_bytes},
        minify_js=True,
        deterministic_nonces=False,
        is_release_sealed=True,
        string_count=len(string_list),
    )

    # STEP 3: Collision-free top-level proprietary engine & security symbol obfuscation
    if not skip_symbols:
        symbols = discover_safe_engine_symbols(meine_dir, root_dir)
        used_obf: set[str] = set()
        rename_map: dict[str, str] = {}
        for sym in symbols:
            while True:
                cand = f"_M{secrets.token_hex(3)}"
                if cand not in used_obf:
                    used_obf.add(cand)
                    rename_map[sym] = cand
                    break

        ident_rx = re.compile(r"\b(?:" + "|".join(re.escape(s) for s in sorted(symbols, key=len, reverse=True)) + r")\b")
        total_sym_hits = 0
        for sf in sorted(meine_dir.rglob("*.swift")):
            orig = sf.read_text(encoding="utf-8")
            new_txt, hits = obfuscate_identifiers_in_swift(orig, rename_map, ident_rx)
            if hits > 0:
                sf.write_text(new_txt, encoding="utf-8")
                total_sym_hits += hits

        print(
            f"[harden_release] Step 3 (Symbol Obfuscation): renamed {len(symbols)} proprietary engine/security types "
            f"({total_sym_hits} identifier occurrences)"
        )

    # STEP 4: Strip comments & whitespace from Metal shader source files before Metal toolchain compilation
    metal_count = 0
    for mf in sorted(meine_dir.rglob("*.metal")):
        orig = mf.read_text(encoding="utf-8")
        stripped = strip_metal_comments(orig)
        mf.write_text(stripped, encoding="utf-8")
        metal_count += 1
        print(f"[harden_release] Step 4 (Metal Hardening): {mf.name} {len(orig)} -> {len(stripped)} bytes")

    print(f"[harden_release] ALL 4 RELEASE HARDENING PASSES COMPLETED CLEANLY ({metal_count} Metal shaders stripped).")


def main() -> None:
    parser = argparse.ArgumentParser(description="Meine Release-Only Hardening & Obfuscation Pipeline")
    parser.add_argument("--root", type=Path, default=ROOT, help="Workspace root directory (for dry-run testing)")
    parser.add_argument("--skip-symbols", action="store_true", help="Skip symbol obfuscation pass")
    args = parser.parse_args()
    harden_workspace(args.root.resolve(), skip_symbols=args.skip_symbols)


if __name__ == "__main__":
    main()
