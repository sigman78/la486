#!/usr/bin/env python3
"""Check the four CoreMark logs from each machine and compare single-context rates."""
import argparse
import re
from math import isclose
from pathlib import Path
from statistics import median


def read_run(path, kind):
    text = path.read_text()
    if (text.count('Correct operation validated.') != 1 or 'ERROR' in text or 'Parallel ' in text
            or text.count('run parameters for coremark.') != 1 or f'2K {kind} run parameters' not in text):
        raise ValueError(f'{path} needs one validated 2K {kind} run')

    def field(label):
        match = re.search(r'^' + re.escape(label) + r' *: (.+)$', text, re.M)
        if not match:
            raise ValueError(f'{path} is missing {label}')
        return match[1]

    seconds = float(field('Total time (secs)'))
    rate = float(field('Iterations/Sec'))
    count = int(field('Iterations'))
    if seconds < 10 or count <= 0 or not isclose(seconds * rate, count, abs_tol=0.01):
        raise ValueError(f'{path} has a short run or inconsistent timing')
    crcs = tuple(field(key) for key in ('seedcrc', '[0]crclist', '[0]crcmatrix', '[0]crcstate', '[0]crcfinal'))
    build = (field('Compiler version'), field('Compiler flags'))
    return count, crcs, rate, build


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('dos', type=Path)
    parser.add_argument('riscv', type=Path)
    args = parser.parse_args()
    try:
        rates, expected = [], {}
        for folder in (args.dos, args.riscv):
            runs = []
            builds = set()
            for name in ('PERF1', 'PERF2', 'PERF3', 'VALID'):
                path = folder / (name + '.LOG')
                kind = 'validation' if name == 'VALID' else 'performance'
                count, crcs, rate, build = read_run(path, kind)
                builds.add(build)
                if len(builds) != 1:
                    raise ValueError(f'{folder} mixes compiler versions or flags')
                if kind in expected and expected[kind] != (count, crcs):
                    raise ValueError(f'{path} has a different iteration count or CRCs')
                expected[kind] = count, crcs
                if kind == 'performance':
                    runs.append(rate)
            rates.append(median(runs))
            print(f'{folder}  {rates[-1]:.3f} iterations/s (median of 3)')
        print(f'Both seed sets validated. DOS / RISC-V = {rates[0] / rates[1]:.3f}x')
    except (OSError, ValueError) as error:
        parser.error(str(error))


if __name__ == '__main__':
    main()
