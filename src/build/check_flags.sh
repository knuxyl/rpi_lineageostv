#!/bin/sh
# Check compiler commands by their effective (last) flags, not token presence.
#
# Modes:
#   android          read `ninja -t commands systemimage vendorimage` from stdin
#   chromium         read `ninja -t commands system_webview_64_apk` from stdin
#   chromium-rust    inspect *.rsp.rust under --root
#   kernel           inspect *.cmd under --root
set -eu

usage() {
  cat <<'EOF'
usage: check_flags.sh MODE [--label LABEL] [--mcpu CPU] [--root DIR]
modes: android, chromium, chromium-rust, kernel
EOF
}

die() {
  echo "check_flags.sh: $*" >&2
  exit 2
}

mode=""
label=""
mcpu="cortex-a76+crc+crypto"
root=""
while [ $# -gt 0 ]; do
  case "$1" in
    android|chromium|chromium-rust|kernel)
      if [ -n "$mode" ]; then
        die "only one mode may be given"
      fi
      mode=$1
      shift
      ;;
    --mcpu)
      [ $# -ge 2 ] || die "--mcpu requires a value"
      mcpu=$2
      shift 2
      ;;
    --mcpu=*)
      mcpu=${1#*=}
      shift
      ;;
    --label)
      [ $# -ge 2 ] || die "--label requires a value"
      label=$2
      shift 2
      ;;
    --label=*)
      label=${1#*=}
      shift
      ;;
    --root)
      [ $# -ge 2 ] || die "--root requires a value"
      root=$2
      shift 2
      ;;
    --root=*)
      root=${1#*=}
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      die "unknown argument: $1"
      ;;
  esac
done

[ -n "$mode" ] || die "a mode is required"
[ -n "$label" ] || die "--label is required"
case "$mode" in
  chromium-rust|kernel)
    [ -n "$root" ] || die "--root is required for $mode"
    ;;
esac

COMMON_AWK='
function basename_of(s) {
  sub(/^.*\//, "", s)
  return s
}
function clang_compile(tokens, n, i, base) {
  found_c = 0
  for (i = 1; i <= n; i++) {
    if (tokens[i] == "-c") found_c = 1
  }
  if (!found_c) return 0
  for (i = 1; i <= n; i++) {
    base = basename_of(tokens[i])
    if (base == "clang" || base == "clang++" || base == "clang-real" ||
        base == "clang++-real" || base ~ /^clang(\+\+)?-[0-9]+$/) {
      return 1
    }
  }
  return 0
}
function target_of(tokens, n, i, t) {
  target = ""
  for (i = 1; i <= n; i++) {
    t = tokens[i]
    if ((t == "-target" || t == "--target") && i < n) {
      target = tokens[i + 1]
    } else if (substr(t, 1, 8) == "-target=") {
      target = substr(t, 9)
    } else if (substr(t, 1, 9) == "--target=") {
      target = substr(t, 10)
    }
  }
  return target
}
function output_of(tokens, n, i) {
  for (i = 1; i <= n; i++) {
    if (tokens[i] == "-o" && i < n) return tokens[i + 1]
  }
  if (n > 0) return tokens[n]
  return "?"
}
function last_opt(tokens, n, i, value) {
  value = "None"
  for (i = 1; i <= n; i++) {
    if (tokens[i] ~ /^-O([0-3sgz]|fast)?$/) value = tokens[i]
  }
  return value
}
function last_mcpu(tokens, n, i, value) {
  value = "None"
  for (i = 1; i <= n; i++) {
    if (substr(tokens[i], 1, 6) == "-mcpu=") value = tokens[i]
  }
  return value
}
function last_lto(tokens, n, i, value) {
  value = "None"
  for (i = 1; i <= n; i++) {
    if (tokens[i] == "-fno-lto" || tokens[i] == "-flto" ||
        substr(tokens[i], 1, 6) == "-flto=") value = tokens[i]
  }
  return value
}
function trim(s) {
  gsub(/^[ \t\r\n]+|[ \t\r\n]+$/, "", s)
  return s
}
function rust_problem(tokens, n, mcpu_cpu, i, token, value, eq, key, val,
                      parts, np, p, name, optval, ltoval, cpuval, missing, sep) {
  delete options
  delete features
  target = ""
  i = 1
  while (i <= n) {
    token = tokens[i]
    if (token == "--target" && i < n) {
      target = tokens[i + 1]
      i += 2
      continue
    }
    if (substr(token, 1, 9) == "--target=") {
      target = substr(token, 10)
      i++
      continue
    }
    value = ""
    if (token == "-C" && i < n) {
      value = tokens[i + 1]
      i += 2
    } else if (substr(token, 1, 2) == "-C" && length(token) > 2) {
      value = substr(token, 3)
      i++
    } else {
      i++
      continue
    }
    eq = index(value, "=")
    if (eq == 0) continue
    key = substr(value, 1, eq - 1)
    val = substr(value, eq + 1)
    if (key == "target-feature") {
      np = split(val, parts, ",")
      for (p = 1; p <= np; p++) {
        if (substr(parts[p], 1, 1) == "-") {
          delete features[substr(parts[p], 2)]
        } else if (substr(parts[p], 1, 1) == "+") {
          features[substr(parts[p], 2)] = 1
        } else if (parts[p] != "") {
          features[parts[p]] = 1
        }
      }
    } else {
      options[key] = val
    }
  }
  RP_TARGET = target
  RP_PROBLEMS = ""
  if (target == "" || substr(target, 1, 21) != "aarch64-linux-android") return
  problems = ""
  if (!("opt-level" in options)) {
    problems = problems "opt-level=None"
  } else if (options["opt-level"] != "3") {
    problems = problems "opt-level=" options["opt-level"]
  }
  if (!("lto" in options)) {
    if (problems != "") problems = problems ", "
    problems = problems "lto=None"
  } else if (options["lto"] != "thin") {
    if (problems != "") problems = problems ", "
    problems = problems "lto=" options["lto"]
  }
  if (!("target-cpu" in options)) {
    if (problems != "") problems = problems ", "
    problems = problems "target-cpu=None"
  } else if (options["target-cpu"] != mcpu_cpu) {
    if (problems != "") problems = problems ", "
    problems = problems "target-cpu=" options["target-cpu"]
  }
  missing = ""
  sep = ""
  if (!("aes" in features)) { missing = missing sep "aes"; sep = "," }
  if (!("sha2" in features)) { missing = missing sep "sha2"; sep = "," }
  if (!("crc" in features)) { missing = missing sep "crc"; sep = "," }
  if (missing != "") {
    if (problems != "") problems = problems ", "
    problems = problems "missing target-feature " missing
  }
  RP_PROBLEMS = problems
}
function android_optout(line, i) {
  for (i = 1; i <= android_optout_n; i++) {
    if (index(line, android_optout_pat[i]) > 0) return 1
  }
  return 0
}
function report_failures(label, fail, n, limit, i, shown) {
  shown = limit
  if (n < shown) shown = n
  for (i = 1; i <= shown; i++) {
    print "FAIL " label ": " fail[i] > "/dev/stderr"
  }
  if (n > limit) {
    print "FAIL " label ": ... and " (n - limit) " more" > "/dev/stderr"
  }
}
'

awk_android() {
  awk -v label="$label" -v mcpu="$mcpu" "
$COMMON_AWK
BEGIN {
  android_optout_pat[1] = \"_lto-none\"
  android_optout_pat[2] = \"/bionic/libc/\"
  android_optout_pat[3] = \"/bionic/libm/\"
  android_optout_pat[4] = \"/external/boringssl/libcrypto_baremetal/\"
  android_optout_pat[5] = \"/external/boringssl/bcm_object/\"
  android_optout_pat[6] = \"/external/boringssl/libbssl_sys_raw_staticfns/\"
  android_optout_pat[7] = \"/external/cronet/stable/third_party/boringssl/\"
  android_optout_pat[8] = \"/external/libyuv/\"
  android_optout_pat[9] = \"/external/libfuse/\"
  android_optout_pat[10] = \"/external/open-dice/\"
  android_optout_pat[11] = \"/external/dtc/\"
  android_optout_pat[12] = \"/external/rust/\"
  android_optout_pat[13] = \"/external/minijail/libminijail_gen_\"
  android_optout_pat[14] = \"/external/sqlite/dist/libsqlite/\"
  android_optout_pat[15] = \"/system/libfmq/\"
  android_optout_pat[16] = \"/art/perfetto_hprof/\"
  android_optout_pat[17] = \"/art/tools/cpp-define-generator/\"
  android_optout_n = 17
  all_cc = preprocess = stubs = dev_cc = 0
  thin = full = optout = rust_total = 0
  lto_links = lto_o3 = lto_o0 = 0
  o_n = m_n = l_n = r_n = mme_n = lb_n = 0
}
{
  line = \$0
  sub(/\r\$/, \"\", line)
  if (index(line, \"clang\") > 0 && index(line, \" -c \") > 0) {
    n = split(line, tokens)
    if (!clang_compile(tokens, n)) next
    is_preprocess = 0
    for (i = 1; i <= n; i++) if (tokens[i] == \"-E\") is_preprocess = 1
    if (is_preprocess) { preprocess++; next }
    if (index(line, \"/gen/stub.\") > 0) { stubs++; next }
    all_cc++
    out = output_of(tokens, n)
    opt = last_opt(tokens, n)
    if (opt != \"-O3\") o_bad[++o_n] = out \" has effective \" opt
    math_ok = 0
    for (i = 1; i <= n; i++) {
      if (tokens[i] == \"-fno-math-errno\" || tokens[i] == \"-ffast-math\" || tokens[i] == \"-Ofast\") math_ok = 1
      else if (tokens[i] == \"-fmath-errno\") math_ok = 0
    }
    if (!math_ok) mme_bad[++mme_n] = out \" does not disable math errno\"
    target = target_of(tokens, n)
    if (!(target ~ /^aarch64-linux-android/ || target ~ /^aarch64_lfi-/)) next
    dev_cc++
    m = last_mcpu(tokens, n)
    if (m != \"-mcpu=\" mcpu) mcpu_bad[++m_n] = out \" has effective \" m
    lto = last_lto(tokens, n)
    if (lto == \"-flto=thin\") {
      thin++
    } else if (lto == \"-flto\" || lto == \"-flto=full\") {
      full++
    } else if (android_optout(line)) {
      optout++
    } else {
      lto_bad[++l_n] = out \" has effective \" lto
    }
  } else if (index(line, \"clang\") > 0 && index(line, \" -flto=thin \") > 0 &&
             index(line, \" -c \") == 0 && index(line, \" -o \") > 0) {
    n = split(line, tokens)
    target = target_of(tokens, n)
    if (target ~ /^aarch64-linux-android/ || target ~ /^aarch64_lfi-/) {
      lto_links++
      lvl = \"unset\"
      limit = \"\"
      for (i = 1; i <= n; i++) {
        if (tokens[i] ~ /^-Wl,--lto-O[0-9]$/) lvl = tokens[i]
        if (tokens[i] ~ /-import-instr-limit=[0-9]+$/) limit = tokens[i]
      }
      if (lvl == \"-Wl,--lto-O3\") lto_o3++
      else if (lvl == \"-Wl,--lto-O0\") lto_o0++
      else lb_bad[++lb_n] = output_of(tokens, n) \" has ThinLTO level \" lvl
      if (limit == \"\") lb_bad[++lb_n] = output_of(tokens, n) \" has no import-instr-limit\"
      else if (limit !~ /-import-instr-limit=40$/) lb_bad[++lb_n] = output_of(tokens, n) \" has \" limit
    }
  } else if (index(line, \"/rustc \") > 0 || line ~ /\/rustc[ \t]*\$/) {
    n = split(line, tokens)
    rust_problem(tokens, n, \"cortex-a76\")
    target = RP_TARGET
    if (target == \"\") next
    if (substr(target, 1, 21) != \"aarch64-linux-android\") next
    rust_total++
    if (RP_PROBLEMS != \"\") {
      rust_bad[++r_n] = output_of(tokens, n) \": \" RP_PROBLEMS
    }
  }
}
END {
  f = 0
  for (i = 1; i <= o_n; i++) fail[++f] = \"C/C++ O3: \" o_bad[i]
  for (i = 1; i <= m_n; i++) fail[++f] = \"device mcpu: \" mcpu_bad[i]
  for (i = 1; i <= l_n; i++) fail[++f] = \"device LTO: \" lto_bad[i]
  for (i = 1; i <= r_n; i++) fail[++f] = \"device Rust: \" rust_bad[i]
  for (i = 1; i <= mme_n; i++) fail[++f] = \"C/C++ math errno: \" mme_bad[i]
  for (i = 1; i <= lb_n; i++) fail[++f] = \"device LTO link: \" lb_bad[i]
  if (lto_links < 1) fail[++f] = \"no device ThinLTO link commands found\"
  if (f > 0) {
    report_failures(label, fail, f, 8)
    exit 1
  }
  printf \"%s: %d C/C++ compiles, all effective -O3 with math errno disabled (%d preprocess-only and %d generated-stub compiles skipped); device %d: all effective -mcpu=%s, %d ThinLTO, %d full LTO (CFI), %d explicit non-LTO opt-outs\n\", label, all_cc, preprocess, stubs, dev_cc, mcpu, thin, full, optout
  printf \"%s: %d device ThinLTO links, all explicit O3/O0 (O3: %d, explicit O0: %d) with import-instr-limit=40\n\", label, lto_links, lto_o3, lto_o0
  printf \"%s: %d device Rust compiles, all effective -C opt-level=3, lto=thin, target-cpu=cortex-a76, +aes,+sha2,+crc\n\", label, rust_total
}
"
}

awk_chromium() {
  awk -v label="$label" -v mcpu="$mcpu" "
$COMMON_AWK
BEGIN { total = 0; lto_link_total = 0; nfail = 0 }
{
  line = \$0
  sub(/\r\$/, \"\", line)
  if (index(line, \"clang\") > 0 && index(line, \" -c \") == 0 &&
      index(line, \" -flto=thin \") > 0 && index(line, \"libwebviewchromium.so\") > 0 &&
      index(line, \"--collect-inputs-only\") == 0) {
    n = split(line, tokens)
    target = target_of(tokens, n)
    if (substr(target, 1, 21) == \"aarch64-linux-android\") {
      lto_link_total++
      has_o3 = 0
      for (i = 1; i <= n; i++) {
        if (tokens[i] == \"-Wl,--lto-O3\") has_o3 = 1
      }
      if (!has_o3) fail[++nfail] = \"libwebviewchromium.so link has no -Wl,--lto-O3\"
    }
    next
  }
  if (index(line, \"clang\") == 0 || index(line, \" -c \") == 0) next
  n = split(line, tokens)
  if (!clang_compile(tokens, n)) next
  target = target_of(tokens, n)
  if (substr(target, 1, 21) != \"aarch64-linux-android\") next
  out = output_of(tokens, n)
  is_asm = 0
  for (i = 1; i <= n; i++) {
    if (tokens[i] ~ /[.][Ss]\$/) is_asm = 1
  }
  if (is_asm) next
  total++
  opt = last_opt(tokens, n)
  m = last_mcpu(tokens, n)
  lto = last_lto(tokens, n)
  if (opt != \"-O3\") fail[++nfail] = out \" has effective \" opt
  if (m != \"-mcpu=\" mcpu) fail[++nfail] = out \" has effective \" m
  if (lto != \"-flto=thin\") fail[++nfail] = out \" has effective LTO \" lto
}
END {
  if (total < 1) fail[++nfail] = \"no Android arm64 C/C++ compiles found\"
  if (lto_link_total < 1) fail[++nfail] = \"no Android arm64 libwebviewchromium.so ThinLTO link found\"
  if (nfail > 0) {
    report_failures(label, fail, nfail, 8)
    exit 1
  }
  printf \"%s: %d Android arm64 C/C++ compiles, all effective -O3, -mcpu=%s, -flto=thin; %d libwebviewchromium.so link(s) at -Wl,--lto-O3\n\", label, total, mcpu, lto_link_total
}
"
}

awk_chromium_rust() {
  find "$root" -type f -name '*.rsp.rust' -print 2>/dev/null | sort | awk -v label="$label" -v root="$root" "
$COMMON_AWK
function relpath(path, base, prefix) {
  prefix = base
  sub(/\/+\$/, \"\", prefix)
  if (prefix == \"\") return path
  if (index(path, prefix \"/\") == 1) return substr(path, length(prefix) + 2)
  return path
}
function process(path, text, n, tokens, i) {
  n = split(text, tokens)
  rust_problem(tokens, n, \"cortex-a76\")
  target = RP_TARGET
  if (target == \"\" || substr(target, 1, 21) != \"aarch64-linux-android\") {
    fail[++nfail] = path \" is not an Android arm64 Rust compile\"
    return
  }
  count++
  if (RP_PROBLEMS != \"\") fail[++nfail] = path \": \" RP_PROBLEMS
}
BEGIN { count = 0; nfail = 0 }
{
  path = \$0
  text = \"\"
  while ((getline line < path) > 0) {
    if (length(text) < 1000000) {
      add = line \"\n\"
      rem = 1000000 - length(text)
      if (length(add) > rem) add = substr(add, 1, rem)
      text = text add
    }
  }
  close(path)
  process(path, text)
}
END {
  if (count < 1) fail[++nfail] = \"no target Rust response files found\"
  if (nfail > 0) {
    report_failures(label, fail, nfail, 8)
    exit 1
  }
  printf \"%s: %d target Rust response files, all effective -C opt-level=3, lto=thin, target-cpu=cortex-a76, +aes,+sha2,+crc\n\", label, count
}
"
}

awk_kernel() {
  if [ -d "$root" ]; then
    find "$root" -type f -name '*.cmd' -print 2>/dev/null
  fi | sort | awk -v label="$label" -v mcpu="$mcpu" -v root="$root" "
$COMMON_AWK
function relpath(path, base, prefix) {
  prefix = base
  sub(/\/+\$/, \"\", prefix)
  if (prefix == \"\") return path
  if (index(path, prefix \"/\") == 1) return substr(path, length(prefix) + 2)
  return path
}
function kernel_o0_optout(rel) {
  return rel == \"crypto/.jitterentropy.o.cmd\" ||
         rel == \"crypto/.jitterentropy-fips.o.cmd\"
}
function process(path, text, rel, nlines, lines, li, line, val, pos, source_c,
                 savedcmd, n, tokens, i, target, opt, m, lto, saw_rustc, has_nogm) {
  rel = relpath(path, root)
  nlines = split(text, lines, \"\n\")
  savedcmd = \"\"
  source_c = 0
  for (li = 1; li <= nlines; li++) {
    line = lines[li]
    sub(/\r\$/, \"\", line)
    if (substr(line, 1, 9) == \"savedcmd_\") {
      val = line
      pos = index(line, \":=\")
      if (pos > 0) val = substr(line, pos + 2)
      savedcmd = trim(val)
    } else if (substr(line, 1, 7) == \"source_\") {
      val = line
      pos = index(line, \":=\")
      if (pos > 0) val = substr(line, pos + 2)
      val = trim(val)
      if (length(val) >= 2 && substr(val, length(val) - 1) == \".c\") source_c = 1
    }
  }
  if (savedcmd == \"\") return
  n = split(savedcmd, tokens)
  target = target_of(tokens, n)
  if (target == \"aarch64-linux-gnu\" && source_c && clang_compile(tokens, n)) {
    total++
    opt = last_opt(tokens, n)
    m = last_mcpu(tokens, n)
    lto = last_lto(tokens, n)
    if (opt != \"-O3\") {
      if (kernel_o0_optout(rel) && opt == \"-O0\") {
        o0_optout++
      } else {
        fail[++nfail] = rel \" has effective \" opt
      }
    }
    if (m != \"-mcpu=\" mcpu) fail[++nfail] = rel \" has effective \" m
    if (lto == \"-fno-lto\" || lto == \"None\") {
      no_lto++
    } else {
      fail[++nfail] = rel \" has effective LTO \" lto
    }
    has_nogm = 0
    for (i = 1; i <= n; i++) {
      if (tokens[i] == \"-mno-global-merge\") has_nogm = 1
    }
    if (!has_nogm) fail[++nfail] = rel \" lacks -mno-global-merge\"
  } else {
    saw_rustc = 0
    for (i = 1; i <= n; i++) {
      if (basename_of(tokens[i]) == \"rustc\") saw_rustc = 1
    }
    if (saw_rustc) {
      rust_problem(tokens, n, \"cortex-a76\")
      target = RP_TARGET
      if (target != \"\" && substr(target, 1, 21) == \"aarch64-linux-android\") {
        rust_total++
        if (RP_PROBLEMS != \"\") fail[++nfail] = rel \" Rust: \" RP_PROBLEMS
      }
    }
  }
}
BEGIN { total = 0; no_lto = 0; o0_optout = 0; rust_total = 0; nfail = 0 }
{
  path = \$0
  text = \"\"
  while ((getline line < path) > 0) {
    if (length(text) < 1000000) {
      add = line \"\n\"
      rem = 1000000 - length(text)
      if (length(add) > rem) add = substr(add, 1, rem)
      text = text add
    }
  }
  close(path)
  process(path, text)
}
END {
  if (total < 1) fail[++nfail] = \"no target C objects found\"
  if (nfail > 0) {
    report_failures(label, fail, nfail, 8)
    exit 1
  }
  printf \"%s: %d target C objects, all effective -O3 except %d source-required -O0 jitterentropy objects, all effective -mcpu=%s, no LTO, GlobalMerge disabled\n\", label, total, o0_optout, mcpu
  if (rust_total > 0) {
    printf \"%s: %d device Rust objects, all effective -C opt-level=3, lto=thin, target-cpu=cortex-a76, +aes,+sha2,+crc\n\", label, rust_total
  }
}
"
}

case "$mode" in
  android)
    awk_android
    ;;
  chromium)
    awk_chromium
    ;;
  chromium-rust)
    awk_chromium_rust
    ;;
  kernel)
    awk_kernel
    ;;
esac
