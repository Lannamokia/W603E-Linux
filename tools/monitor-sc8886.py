#!/usr/bin/env python3
"""Read-only W603E #14/#15 comparison. No raw register reads (faults clear on read)."""
from datetime import datetime
from pathlib import Path
import argparse
import time


def read(path):
    try:
        return path.read_text().strip()
    except OSError:
        return '?'


def irq_count(path):
    for line in read(path).splitlines():
        if line.endswith(('w603e-acok', 'bq25700_irq')):
            # Do not count the GPIO number following the interrupt controller name.
            count = 0
            for token in line.partition(':')[2].split():
                if not token.isdecimal():
                    break
                count += int(token)
            return str(count)
    return '?'


def sample(root):
    supplies = root / 'sys/class/power_supply'
    ac = supplies / 'bq25700-charger'
    pack = supplies / 'sbs-0-000b'
    leds = root / 'sys/class/leds'
    return [read(ac / key) for key in ('online', 'status', 'health', 'input_current_limit',
                                        'constant_charge_current', 'constant_charge_voltage')] + [
        read(pack / key) for key in ('status', 'current_now', 'voltage_now', 'temp', 'capacity',
                                      'constant_charge_current_max', 'constant_charge_voltage_max', 'health')
    ] + [read(leds / 'battery_charging/brightness'), read(leds / 'battery_full/brightness'),
         irq_count(root / 'proc/interrupts'), read(root / 'sys/bus/platform/devices/fe8a0000.usb2-phy/otg_mode')]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('-n', type=int, default=90, help='samples at one second intervals')
    args = parser.parse_args()
    if args.n < 1:
        parser.error('positive sample count required')
    root = Path('/')
    supplies = root / 'sys/class/power_supply'
    print('#', read(root / 'proc/sys/kernel/version'), read(supplies / 'bq25700-charger/model_name'),
          read(supplies / 'sbs-0-000b/model_name'), '  ? = unavailable')
    print('time\tac\tcharger\tcharger_health\tiin_uA\tset_uA\tset_uV\tsbs\tactual_uA\tpack_uV\t'
          'temp_dC\tsoc_pct\trequest_uA\trequest_uV\tsbs_health\tred\tgreen\tirq_total\tusb0')
    for i in range(args.n):
        if i:
            time.sleep(1)
        print(datetime.now().astimezone().isoformat(timespec='seconds'), *sample(root), sep='\t', flush=True)


if __name__ == '__main__':
    main()
