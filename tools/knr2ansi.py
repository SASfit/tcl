#!/usr/bin/env python3
"""SASfit addition (not part of the official Tcl distribution).

Convert K&R style function definitions in Tcl 8.4 sources to ANSI C
prototypes in the style of Tcl 8.5/8.6:

    int                               int
    Tcl_Foo(interp, objc)             Tcl_Foo(
        Tcl_Interp *interp;  /* c */      Tcl_Interp *interp,  /* c */
        int objc;            /* c */      int objc)            /* c */
    {                                 {

Only the definition header changes: the parameter declaration lines and
their comments are kept as they are, ';' becomes ',' (or ')' for the last
parameter), and declarations are put into the order of the parameter list.
A definition with an empty parameter list becomes 'Name(void)'.

Anything unusual (preprocessor lines between header and body, parameters
that cannot be matched, ...) is not converted but reported, for manual
conversion.

Usage: knr2ansi.py [--check] file.c ...
  --check   only report what would be converted, do not write files

Used for the conversion of this source tree (December 2026):
  python3 tools/knr2ansi.py generic/*.c generic/*.h unix/*.c \
      unix/dltest/*.c win/*.c macosx/*.c compat/*.c tools/*.c
followed by manual conversion of 7 definitions with #ifdef'ed parameters
(tclHash.c: 4, tclCompile.c, tclExecute.c, tclCompCmds.c: TCL_TIP280) and
by reverting 9 files that are not built on any platform used here and
could therefore not be verified: unix/tclLoad{Aout,Dld,Next,OSF,Shl}.c,
unix/tclXtNotify.c, unix/tclXtTest.c, compat/opendir.c, compat/waitpid.c.
Later: generic/tclGetDate.y (the source of tclDate.c, now consistent with
it) and Tcl_AllocStatBuf() in tclFileName.c (by hand: '() {' on one line).

Each converted file was verified by comparing the machine code (objdump -d)
of its object file before and after the conversion.
"""
import re
import sys

IDENT = r'[A-Za-z_][A-Za-z0-9_]*'
# header: optional prefix (return type on the same line), name, (ident list)
HEADER_START = re.compile(r'^(?P<prefix>(?:' + IDENT + r'[ \t\*]+)*\**)(?P<name>' + IDENT + r')[ \t]*\((?P<rest>.*)$')
KEYWORDS = {'if', 'while', 'for', 'switch', 'return', 'sizeof', 'case', 'do', 'else'}


def code_parts(line, in_comment):
    """Split a line into code text (comments removed) and the comment state
    at the end of the line. Returns (code, in_comment_at_end, semicolon_pos)
    where semicolon_pos is the index of the first ';' in code (or -1)."""
    code = []
    i = 0
    semi = -1
    n = len(line)
    while i < n:
        if in_comment:
            j = line.find('*/', i)
            if j < 0:
                return ''.join(code), True, semi
            i = j + 2
            in_comment = False
            continue
        if line.startswith('/*', i):
            in_comment = True
            i += 2
            continue
        c = line[i]
        if c == ';' and semi < 0:
            semi = i
        code.append(c)
        i += 1
    return ''.join(code), in_comment, semi


def split_top_level(text, sep=','):
    parts, depth, cur = [], 0, []
    for c in text:
        if c in '([':
            depth += 1
        elif c in ')]':
            depth -= 1
        if c == sep and depth == 0:
            parts.append(''.join(cur))
            cur = []
        else:
            cur.append(c)
    parts.append(''.join(cur))
    return parts


def find_name(decl, names):
    """The parameter name declared by a declarator: the last identifier
    outside of the innermost parameter lists that is in names."""
    found = [m.group(0) for m in re.finditer(IDENT, decl) if m.group(0) in names]
    return found[-1] if found else None


class Skip(Exception):
    pass


def convert_definition(lines, start):
    """Try to convert the K&R definition whose header starts at lines[start].
    Returns (new_lines, end_index_exclusive) or raises Skip."""
    m = HEADER_START.match(lines[start])
    if not m or m.group('name') in KEYWORDS:
        raise Skip(None)
    # collect the identifier list, possibly over several lines
    rest = m.group('rest')
    hdr_end = start
    text = rest
    while ')' not in text:
        hdr_end += 1
        if hdr_end >= len(lines) or hdr_end - start > 5:
            raise Skip(None)
        text += ' ' + lines[hdr_end].strip()
    inner, _, after = text.partition(')')
    if after.strip() != '':
        raise Skip(None)
    if not re.fullmatch(r'\s*(' + IDENT + r'(\s*,\s*' + IDENT + r')*)?\s*', inner):
        raise Skip(None)
    params = [p.strip() for p in inner.split(',')] if inner.strip() else []
    if params == ['void']:
        raise Skip(None)          # already ANSI: Name(void)
    # declaration block up to the line starting with '{'
    j = hdr_end + 1
    block = []
    while j < len(lines) and not lines[j].startswith('{'):
        if lines[j].startswith('#'):
            raise Skip('preprocessor line in parameter declarations')
        if lines[j] and not lines[j][0].isspace() and ';' not in lines[j]:
            raise Skip(None)      # not a definition (e.g. a call or macro)
        block.append(lines[j])
        j += 1
        if j - hdr_end > 80:
            raise Skip(None)
    if j >= len(lines):
        raise Skip(None)
    if not params:
        if any(l.strip() for l in block):
            raise Skip(None)
        prefix = m.group('prefix')
        return [prefix + m.group('name') + '(void)'] + block, j
    if not any(';' in l for l in block):
        raise Skip(None)

    # group block lines into items (one declaration each, with its comments)
    items = []           # dict(lines=[...], semi=(line_idx, col), code=str)
    in_comment = False
    cur = None
    pending = []         # comment lines before the first declaration
    for line in block:
        stripped = line.strip()
        starts_code = (not in_comment) and stripped and not stripped.startswith('/*')
        if starts_code and (cur is None or cur['complete']):
            cur = dict(lines=pending + [], code='', semi=None, complete=False)
            pending = []
            items.append(cur)
        code, in_comment_new, semi = code_parts(line, in_comment)
        if cur is None:
            pending.append(line)
            in_comment = in_comment_new
            continue
        if not cur['complete']:
            if semi >= 0:
                cur['code'] += code[:semi]
                cur['semi'] = (len(cur['lines']), semi)
                cur['complete'] = True
                if code[semi + 1:].strip():
                    raise Skip('code after ";" in a parameter declaration')
            else:
                cur['code'] += code + ' '
        elif code.strip():
            raise Skip('unexpected code in parameter declarations')
        cur['lines'].append(line)
        in_comment = in_comment_new
    if pending or in_comment:
        raise Skip('comment before the first parameter declaration')
    if not all(it['complete'] for it in items):
        raise Skip('incomplete parameter declaration')

    # map parameter names to items; split multi-declarator items
    pset = set(params)
    by_name = {}
    for it in items:
        decls = split_top_level(it['code'])
        names = [find_name(d, pset) for d in decls]
        if None in names:
            raise Skip('cannot find the parameter name in "%s"' % it['code'].strip())
        if len(decls) == 1:
            by_name[names[0]] = ('item', it)
            continue
        # several declarators share the base type: "int a, *b;"
        first = decls[0]
        pos = first.rfind(names[0])
        k = pos
        while k > 0 and first[k - 1] in ' \t*(':
            k -= 1
        base = first[:k].strip()
        if not base:
            raise Skip('cannot determine the base type of "%s"' % it['code'].strip())
        for idx, (d, nm) in enumerate(zip(decls, names)):
            dd = d.strip() if idx else first[k:].strip()
            by_name[nm] = ('split', it, base + ' ' + dd, idx == len(decls) - 1)
    for p in params:
        if p not in by_name:
            raise Skip('parameter "%s" is not declared (implicit int)' % p)
    if len(by_name) != len(params):
        raise Skip('declared names do not match the parameter list')

    # build the new header
    prefix = m.group('prefix')
    out = [prefix + m.group('name') + '(']
    used_items = set()
    for n, p in enumerate(params):
        last = n == len(params) - 1
        sep = ')' if last else ','
        kind = by_name[p][0]
        if kind == 'item':
            it = by_name[p][1]
            li, col = it['semi']
            new = list(it['lines'])
            ln = new[li]
            new[li] = ln[:col] + sep + ln[col + 1:]
            out.extend(new)
        else:
            _, it, decl, is_last_decl = by_name[p]
            li, col = it['semi']
            indent = re.match(r'[ \t]*', it['lines'][0]).group(0) or '    '
            if is_last_decl:
                # the declaration line keeps its comment (and continuation lines)
                ln = it['lines'][li]
                tail = ln[col + 1:]
                new = [indent + decl + sep + tail] + it['lines'][li + 1:]
                out.extend(new)
            else:
                out.append(indent + decl + sep)
    return out, j


def convert_file(path, write):
    src = open(path, encoding='latin-1').read()
    lines = src.split('\n')
    out = []
    i = 0
    converted = 0
    skipped = []
    while i < len(lines):
        line = lines[i]
        if line and (line[0].isalpha() or line[0] == '_') and '(' in line and not line.rstrip().endswith(';'):
            try:
                new, end = convert_definition(lines, i)
                out.extend(new)
                i = end
                converted += 1
                continue
            except Skip as e:
                if e.args and e.args[0]:
                    skipped.append((i + 1, lines[i].strip(), e.args[0]))
        out.append(line)
        i += 1
    if write and converted:
        open(path, 'w', encoding='latin-1').write('\n'.join(out))
    return converted, skipped


def main():
    args = sys.argv[1:]
    write = True
    if args and args[0] == '--check':
        write = False
        args = args[1:]
    total = 0
    for path in args:
        n, skipped = convert_file(path, write)
        total += n
        print('%-32s converted %4d' % (path, n))
        for ln, text, why in skipped:
            print('    SKIPPED line %d: %s  (%s)' % (ln, text, why))
    print('total converted: %d' % total)


if __name__ == '__main__':
    main()
