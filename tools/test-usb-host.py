#!/usr/bin/python3
"""Exercise role guards on a fake sysfs tree; never write the real USB PHY."""
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch


script = Path(__file__).resolve().parent / 'kde-rootfs-overlay/usr/local/sbin/w603e-usb-host'


class HostTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        ns = {'__name__': 'test_usb_host'}
        exec(compile(script.read_bytes(), str(script), 'exec'), ns)
        self.ns = ns
        ns['DWC'] = self.root / 'fcc00000.usb'
        ns['UDC'] = self.root / 'udc'
        ns['MODE'] = self.root / 'otg_mode'
        ns['OWNED'] = self.root / 'forced'
        ns['Path'] = lambda name: self.root / name.lstrip('/')
        for name, text in {'proc/sys/kernel/osrelease': '6.12.69-g470f9dccbdc4-dirty',
                           'proc/sys/kernel/version': '#14 SMP Mon Dec 28 21:42:34 CST 2026',
                           'sys/module/w603e_usb0_power/initstate': 'live'}.items():
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text + '\n')
        (self.root / 'sys/class/power_supply/bq25700-charger').mkdir(parents=True)
        ns['UDC'].mkdir()
        ns['DWC'].mkdir()
        (self.root / 'sys/class/block').mkdir(parents=True)
        self.hub = ns['DWC'] / 'xhci-hcd.17.auto/usb12/idProduct'
        ns['MODE'].write_text('otg\n')
        (ns['UDC'] / 'state').write_text('not attached\n')
        (ns['UDC'] / 'function').write_text('')

    def switch(self, _):
        if self.ns['MODE'].read_text().strip() == 'host':
            self.hub.parent.mkdir(parents=True, exist_ok=True)
            self.hub.write_text('0002\n')
        else:
            self.hub.unlink(missing_ok=True)

    def native(self):
        (self.root / 'proc/sys/kernel/version').write_text('#15 SMP Tue Dec 29 01:19:52 CST 2026\n')
        (self.root / 'sys/module/w603e_usb0_power/initstate').unlink()
        supply = self.root / 'sys/class/power_supply/bq25700-charger'
        dt = supply / 'device/of_node'
        dt.mkdir(parents=True)
        (dt / 'compatible').write_bytes(b'zte,w603e-v2-sc8886\0')
        (dt / 'board-version').write_bytes((2).to_bytes(4, 'big'))
        (supply / 'model_name').write_text('SC8886\n')
        (supply / 'manufacturer').write_text('Southchip\n')
        (supply / 'online').write_text('0\n')
        return supply

    def test_native_host_with_and_without_ac(self):
        supply = self.native()
        with patch('subprocess.run') as insmod, patch('time.sleep', self.switch):
            for online in ('0', '1'):
                (supply / 'online').write_text(online)
                self.ns['start']()
                self.assertTrue(self.ns['host_ready']())
                self.ns['release']()
                self.assertFalse(self.ns['OWNED'].exists())
            insmod.assert_not_called()

    def test_mesa16_power_gate(self):
        supply = self.native()
        version = self.root / 'proc/sys/kernel/version'
        with patch('subprocess.run') as insmod, patch('time.sleep', self.switch):
            version.write_text('#16 SMP Tue Dec 29 02:56:01 CST 2026\n')
            with self.assertRaisesRegex(SystemExit, 'known W603E'):
                self.ns['prepare_power']()
            version.write_text('#16 SMP Tue Dec 29 02:56:00 CST 2026\n')
            (supply / 'online').write_text('?')
            with self.assertRaisesRegex(SystemExit, 'not ready'):
                self.ns['prepare_power']()
            (supply / 'online').write_text('1')
            self.ns['start']()
            self.assertTrue(self.ns['host_ready']())
            insmod.assert_not_called()

    def test_native_guards(self):
        supply = self.native()
        for name, value in [('model_name', b'BQ25703'), ('manufacturer', b'TI'),
                            ('device/of_node/compatible', b'ti,bq25703\0'),
                            ('device/of_node/board-version', (6).to_bytes(4, 'big')),
                            ('online', b'-1'), ('online', None), ('model_name', None),
                            ('/proc/sys/kernel/osrelease', b'6.12.70'),
                            ('/sys/module/w603e_usb0_power/initstate', b'live')]:
            with self.subTest(name=name), patch('subprocess.run') as insmod, patch('time.sleep'):
                path = self.root / name[1:] if name.startswith('/') else supply / name
                original = path.read_bytes() if path.exists() else None
                path.write_bytes(value) if value is not None else path.unlink()
                with self.assertRaisesRegex(SystemExit, 'staying in OTG'):
                    self.ns['start']()
                insmod.assert_not_called()
                self.assertEqual(self.ns['MODE'].read_text(), 'otg\n')
                self.assertFalse(self.ns['OWNED'].exists())
                path.write_bytes(original) if original is not None else path.unlink()

    def test_native_supply_missing(self):
        self.native().rename(self.root / 'unregistered')
        with patch('subprocess.run') as insmod, patch('time.sleep'), self.assertRaisesRegex(SystemExit, 'SC8886'):
            self.ns['start']()
        insmod.assert_not_called()
        self.assertEqual(self.ns['MODE'].read_text(), 'otg\n')

    def test_native_wait_for_first_sample(self):
        online = self.native() / 'online'
        online.unlink()
        def register(delay):
            online.write_text('1')
            self.switch(delay)
        with patch('subprocess.run') as insmod, patch('time.sleep', register):
            self.ns['start']()
            self.assertTrue(self.ns['host_ready']())
            insmod.assert_not_called()

    def test_wrong_kernel_keeps_otg(self):
        (self.root / 'proc/sys/kernel/version').write_text('#15')
        with self.assertRaisesRegex(SystemExit, '#14'):
            self.ns['start']()
        self.assertEqual(self.ns['MODE'].read_text(), 'otg\n')
        self.assertFalse(self.ns['OWNED'].exists())

    def test_no_quirk_no_host(self):
        (self.root / 'sys/module/w603e_usb0_power/initstate').unlink()
        with patch('subprocess.run') as insmod, self.assertRaisesRegex(SystemExit, 'not active'):
            self.ns['start']()
        insmod.assert_called_once_with(['/usr/sbin/insmod', '/usr/local/lib/w603e/w603e_usb0_power.ko'], check=True)
        self.assertFalse(self.ns['OWNED'].exists())
        self.assertEqual(self.ns['MODE'].read_text(), 'otg\n')

    def test_gadget_attached_during_load(self):
        state = self.root / 'sys/module/w603e_usb0_power/initstate'
        state.unlink()
        def bind(*args, **kwargs):
            state.write_text('live')
            (self.ns['UDC'] / 'function').write_text('g1')
        with patch('subprocess.run', bind):
            self.ns['start']()
        self.assertFalse(self.ns['OWNED'].exists())

    def test_apply_and_release(self):
        with patch('time.sleep', self.switch):
            self.ns['start']()
            self.assertTrue(self.ns['OWNED'].exists())
            self.assertTrue(self.ns['host_ready']())
            self.ns['start']()
            self.ns['release']()
            self.assertFalse(self.ns['OWNED'].exists())
            self.assertEqual(self.ns['MODE'].read_text(), 'otg\n')

    def test_skip_gadget_and_manual_mode(self):
        for field, value in [('state', 'configured'), ('function', 'g1'), ('mode', 'peripheral')]:
            with self.subTest(field=field):
                path = self.ns['MODE'] if field == 'mode' else self.ns['UDC'] / field
                before = path.read_text()
                path.write_text(value)
                self.ns['start']()
                self.assertFalse(self.ns['OWNED'].exists())
                self.assertEqual(path.read_text(), value)
                path.write_text(before)

    def test_already_host_not_claimed(self):
        self.ns['MODE'].write_text('host\n')
        self.switch(0)
        self.ns['start']()
        self.ns['release']()
        self.assertEqual(self.ns['MODE'].read_text(), 'host\n')
        self.assertFalse(self.ns['OWNED'].exists())

    def test_timeout_rolls_back(self):
        with patch('time.sleep', return_value=None), self.assertRaisesRegex(SystemExit, 'No USB0'):
            self.ns['start']()
        self.assertEqual(self.ns['MODE'].read_text(), 'otg\n')
        self.assertFalse(self.ns['OWNED'].exists())

    def test_disk_on_downstream_hub(self):
        with patch('time.sleep', self.switch):
            self.ns['start']()
            disk = self.hub.parent / '12-1/12-1.1/host0/block/sda'
            disk.mkdir(parents=True)
            (self.root / 'sys/class/block/sda').symlink_to(disk)
            with self.assertRaisesRegex(SystemExit, 'Eject'):
                self.ns['release']()
            self.assertTrue(self.ns['OWNED'].exists())
            self.assertEqual(self.ns['MODE'].read_text(), 'host\n')


if __name__ == '__main__':
    unittest.main()
