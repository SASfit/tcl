# Tcl 8.4 for SASfit

This repository contains **Tcl 8.4.20**, the last official release of the
Tcl 8.4 series (June 2013), with the minimal changes required to build it
with current compilers. It is used by [SASfit](https://sasfit.org)
([source](https://github.com/SASfit/SASfit)), which still depends on the
Tcl 8.4 C API. The original upstream README is in [README](README).

Goal: build with current compilers (GCC 15, Clang) on Linux, macOS and
Windows **without changing the behaviour** of Tcl. Every change is a separate,
small commit with an explanation of why it is needed and how it was verified.

## Versioning

Releases are tagged `v8.4.21-sasfit.N`:

- `8.4.21`: based on 8.4.20, with changes beyond the official release
  (there is no official 8.4.21),
- `-sasfit`: origin in the SASfit project, not an official Tcl package,
- `.N`: release counter of this repository.

Note: `info patchlevel` and `TCL_PATCH_LEVEL` still report `8.4.20`.

## Changes compared to the official Tcl 8.4.20

See `git log` for details. In summary:

| Area | Change |
|---|---|
| `generic/tclCmdMZ.c`, `generic/tclScan.c` | function pointers without prototypes replaced by explicit dispatch (C23, GCC 15) |
| `compat/strstr.c` | const-correct definition |
| `win/*.c` | rename of `EXCEPTION_REGISTRATION`, no x86 CPUID assembly on ARM |
| `unix/configure`, `win/configure` | `int main()` in the compiler check |
| `unix/configure`, `unix/configure.in`, `unix/tcl.m4` | test programs fixed for GCC ≥ 14, Clang ≥ 16, C23 (see below) |
| `unix/tclUnixPort.h` | unprototyped `extern double strtod();` removed |
| `unix/tclUnixTest.c` | signal handler of the test binary gets its `int` parameter |
| `generic/`, `unix/`, `win/`, `compat/`, ... | K&R function definitions converted to ANSI C prototypes (`tools/knr2ansi.py`), machine code unchanged |
| `tests/sasfit-*.test` | additional regression tests |
| `build.sh`, `test.sh`, `clean.sh`, `.github/` | build, test and packaging scripts, CI |

### Silent misconfiguration with modern compilers (fixed)

The test programs in `unix/configure` were written for pre-ANSI compilers
(implicit declarations, `main()` without `int`, `extern double strtod();`).
Modern compilers reject them. A test program that fails to compile is
interpreted by configure as a broken C library, without any error, and Tcl is
then built with the replacements from `compat/`. `compat/strtod.c` loses
significant digits when converting strings to numbers, e.g.
`0.000001234567890123456789` becomes `1.23456789012e-06`, and the smallest
normal double becomes `0.0`. The upstream test suite does not detect this.

This affected e.g. Clang 18 with default settings, GCC 14 and GCC 15, and
the released macOS packages up to `v8.4.21-sasfit.3`.

The test programs are fixed in the sources (`configure.in`, `tcl.m4`) and
identically in the generated `configure`, keeping the line count. Tests that
come from autoconf 2.13 internal macros (`AC_HEADER_STDC`, `AC_FUNC_MEMCMP`,
`AC_C_BIGENDIAN`, `AC_C_CHAR_UNSIGNED`) are fixed in `configure` only, so
**they would need to be re-applied if `configure` is ever regenerated with
autoconf 2.13**.

Safeguards against a recurrence:

- `build.sh` aborts if configure selects replacements from `compat/` on
  Linux or macOS (override with `TCL_ALLOW_COMPAT=1`).
- `tests/sasfit-numparse.test` compares string to double conversion bit by
  bit with the correctly rounded IEEE-754 result.

## Building

```sh
sh build.sh release   # or: sh build.sh debug
```

Configures and builds a static Tcl in the source tree, installs it to
`./tcl` and creates the package `tcl_<platform>_<arch>_<mode>.tar.xz`.

Besides the usual installation (`bin/`, `include/`, `lib/` with
`tclConfig.sh` and the script library, `man/`), the package contains
`src/`: the files of the source tree that are needed to build Tk (and
other extensions using Tcl's internals) against the package, with their
relative paths: `generic/` (public and private headers such as
`tclInt.h`), `unix/tclUnixPort.h` or `win/tclWinPort.h` and `win/cat.c`,
`doc/man.macros`, `library/` and `tools/` (the scripts used by Tk's
maintainer targets: `genStubs.tcl`; on Linux/macOS also
`tcltk-man2html.tcl` and `eolFix.tcl`). `TCL_SRC_DIR` in the installed
`tclConfig.sh` points to `src/`, so a separate Tcl source tree is not
needed. After unpacking the package elsewhere, replace the original
install path in `tclConfig.sh` (`TCL_PREFIX`) by the new one.
On Linux/macOS, `src/generic/` also contains `tclDTrace.d`, the definition
of Tcl's DTrace probes, and in debug packages the header `tclDTrace.h`
generated from it (see below). The WinHelp tools are left out (WinHelp is no
longer supported by Windows).

The compiler is taken from `CC` (default: `clang`); additional flags can be
passed with `CFLAGS`. Warning flags meant for compiling only go to
`TCL_EXTRA_WARNINGS` (e.g. `-Werror=old-style-definition`): in `CFLAGS`,
`-Werror` would make configure's test programs fail.
`sh clean.sh` removes all build products.

`build.sh` checks for the required tools before configuring (compiler,
`make`, `sed`, `awk`, `tar`; for DTrace see below) and stops with an error
if one is missing, so that local builds behave like the CI builds.

### DTrace probes (debug builds, Linux and macOS)

Debug builds on Linux and macOS are configured with `--enable-dtrace`:
Tcl's probes (procedure and command entry/return with arguments and
results, bytecode instructions, object creation, `::tcl::dtrace`) are
compiled into the library. They cost nothing measurable until a tracer
attaches. `TCL_DTRACE=0` builds without them, `TCL_DTRACE=1` adds them to
release builds too; Windows is not supported by Tcl.

- Linux: needs SystemTap's `dtrace` and `<sys/sdt.h>` (Debian/Ubuntu:
  `systemtap-sdt-dev`). SystemTap's `dtrace` prints a harmless
  `syntax error near` warning for `tclDTrace.d`; all probes are generated.
- macOS: uses Apple's `dtrace` (part of macOS).

`build.sh` stops if `dtrace` is missing, if configure did not enable DTrace
or if `tclsh` contains no probes. Using the probes needs root rights, e.g.:

```sh
# Linux (bpftrace)
sudo bpftrace -e 'usdt:./tcl/bin/tclsh8.4:tcl:proc__entry { printf("%s\n", str(arg0)); }' \
    -c './tcl/bin/tclsh8.4 script.tcl'
# macOS
sudo dtrace -n 'tcl$target:::proc-entry { printf("%s\n", copyinstr(arg0)); }' \
    -c './tcl/bin/tclsh8.4 script.tcl'
```

On macOS, System Integrity Protection (SIP) restricts DTrace. The CI runners
have SIP disabled; with SIP enabled (the default on Macs), tracing may be
limited.

## Testing

```sh
sh test.sh                  # full Tcl test suite (about 10 000 tests)
sh test.sh 'sasfit-*.test'  # only the SASfit specific tests
```

Run after `build.sh` in the same directory. Unlike `make test`, `test.sh`
exits with an error if a test failed. The output is also written to
`test-results.log`. With `TCL_TEST_RETRY_FAILED=1`, failed tests are run once
more and the run passes if they pass then (they are listed as unstable).
Tests that cannot pass in an environment can be skipped explicitly, e.g.
`TCL_TEST_SKIP='http-4.15' sh test.sh` (CI does this for http-4.15, which
depends on the runner's DNS). Do not run several test suites
on the same machine at the same time: the socket tests use fixed network ports.

## Verification of changes

Changes to C sources that are meant to be purely syntactic are verified by
comparing the machine code before and after the change, built with the same
compiler and flags:

```sh
for o in before/*.o; do
    cmp <(objdump -d --no-show-raw-insn "$o" | tail -n +3) \
        <(objdump -d --no-show-raw-insn "after/$(basename "$o")" | tail -n +3) \
        || echo "differs: $o"
done
```

Changes to `configure` are verified by comparing its results (the
`--cache-file` contents and the generated `Makefile`) with a run of the
unmodified `configure` using a compiler that still accepts the old test
programs (e.g. GCC 13), for several compilers and language standards.

## Continuous integration

GitHub Actions builds and tests on Linux (x86_64, arm64, Clang 15), macOS
(arm64, x86_64, Apple Clang), Windows (x86_64, arm64, MSYS2 Clang) and with
GCC 14 and GCC 15 (C23 by default). K&R function definitions are kept out
by `-Werror=old-style-definition` in the GCC jobs and by a Clang build in
C23 mode (`-std=gnu2x`), which rejects them; both run the full test suite.
Packages are attached to a release when a tag `v*.*.*` is pushed.

## Known issues and next steps

- K&R function definitions remain only in files that are not built on any
  platform used here (`unix/tclLoad{Aout,Dld,Next,OSF,Shl}.c`,
  `unix/tclXtNotify.c`, `unix/tclXtTest.c`, `compat/opendir.c`,
  `compat/waitpid.c`); all others were converted with `tools/knr2ansi.py`.
- Known Tcl 8.4 bug on Windows: `glob` does not prefix file names starting
  with `~` with `./` (Tcl bug 2806250), so a later `file` command on such a
  name may apply tilde substitution. Fixed upstream in Tcl 8.5+ in the path
  object code (`TclNewFSPathObj`); the backport is still open. CI skips
  fileName-20.7 and fileName-20.8 on Windows until then.
- The full test suite is required on all platforms. On Windows, CI also skips
  filesystem-7.1 (needs a DLL, Tcl is built statically), fCmd-30.3 (needs
  C:/pagefile.sys, which only some runners have) and, on ARM64, platform-3.1
  (x86 CPUID). On macOS, CI skips socket-5.1 and socket-5.3 (macOS allows normal
  users to open privileged ports) and the timing tests clock-2.5, timer-2.1 and
  timer-6.5 (a blocking 'after 200' takes up to ~290 ms there), and runs
  failed tests once more (`TCL_TEST_RETRY_FAILED=1`): the shared macOS runners
  stall sometimes, which makes timer tests with small margins fail randomly.
- About 60 warnings about casts between pointers and integers of different
  size (`ClientData` idiom), benign on LP64/LLP64 platforms.
