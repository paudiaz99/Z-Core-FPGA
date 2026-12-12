#!/usr/bin/env python3
"""Small, explicit no-MMU adjustments to pinned application sources."""
import argparse
from pathlib import Path

p = argparse.ArgumentParser(description=__doc__)
p.add_argument('app', choices=['htop', 'lscpu', 'vim'])
p.add_argument('source', type=Path)
a = p.parse_args()

def unsupported_fork(path):
    text = path.read_text()
    # fork is unavailable in the no-MMU libc. Keep optional external helpers
    # on their existing error path; ordinary viewing/editing remains available.
    if 'fork()' in text:
        text = '#include <errno.h>\n' + text.replace('fork()', '(errno = ENOSYS, (pid_t)-1)')
        path.write_text(text)

if a.app == 'htop':
    for name in ['OpenFilesScreen.c', 'TraceScreen.c', 'linux/SystemdMeter.c']:
        unsupported_fork(a.source / name)
    path = a.source / 'linux/SystemdMeter.c'
    text = path.read_text()
    text = text.replace('#include <dlfcn.h>', '#ifndef BUILD_STATIC\n#include <dlfcn.h>\n#endif')
    path.write_text(text)
elif a.app == 'lscpu':
    # Only used to probe external helpers, not to read Linux CPU information.
    for path in (a.source / 'lib').glob('*.c'):
        unsupported_fork(path)
    path = a.source / 'sys-utils/lscpu-cputype.c'
    text = path.read_text()
    # Retain numeric IDs in /proc/cpuinfo, use the explicit vendor/model names
    # in lscpu. Conflicting aliases otherwise create spurious CPU types.
    text = '\n'.join(line for line in text.split('\n')
                     if not ('DEF_PAT_CPUTYPE' in line and
                             ('"mvendorid"' in line or '"uarch"' in line)))
    path.write_text(text)
elif a.app == 'vim':
    # Shell commands require fork; disable them explicitly on this target.
    unsupported_fork(a.source / 'src/os_unix.c')
