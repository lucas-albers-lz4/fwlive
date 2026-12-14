from pathlib import Path
import os
import re
import selectors
import subprocess
import time

root = Path.cwd()
command = [
    'qemu-system-x86_64', '-name', 'fwlive-wan-reboot',
    '-machine', 'q35,accel=kvm', '-cpu', 'host', '-smp', '1', '-m', '128',
    '-display', 'none', '-monitor', 'none', '-serial', 'stdio', '-no-reboot', '-net', 'none',
    '-drive', 'file=guest.qcow2,if=virtio,format=qcow2',
    '-drive', 'file=fixture.ext4,if=virtio,format=raw,readonly=on',
]
(root / 'qemu-command.txt').write_text(' '.join(command) + '\n')
with (root / 'serial.raw').open('wb') as raw:
    with subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT) as vm:
        select = selectors.DefaultSelector()
        select.register(vm.stdout, selectors.EVENT_READ)
        received = bytearray()

        def read_until(pattern, timeout):
            started = time.monotonic()
            while time.monotonic() - started < timeout:
                match = re.search(pattern, received)
                if match:
                    end = match.end()
                    result = bytes(received[:end])
                    del received[:end]
                    return result
                if select.select(0.25):
                    chunk = os.read(vm.stdout.fileno(), 32768)
                    if not chunk:
                        raise RuntimeError(f'QEMU exited {vm.poll()}')
                    raw.write(chunk)
                    raw.flush()
                    received.extend(chunk)
            raise TimeoutError(pattern)

        def send(text):
            vm.stdin.write(text.encode() + b'\n')
            vm.stdin.flush()

        def run(text, marker, timeout=45):
            send(text + "; printf '\\n" + marker + "_%s\\n' \"$?\"")
            result = read_until(b'\\r?\\n' + marker.encode() + b'_[0-9]+\\r?\\n', timeout)
            name = marker.lower().replace('_', '-')
            (root / (name + '.txt')).write_bytes(result.replace(b'\r', b''))
            if not re.search((marker + r'_0\r?\n$').encode(), result):
                raise RuntimeError(f'{marker} failed: {result[-3000:].decode(errors="replace")}')
            print(marker + ' succeeded', flush=True)

        try:
            read_until(b'Please press Enter to activate this console.', 40)
            send('')
            read_until(b'root@[^:]+:[^#]*# ', 25)
            mode = 'active'
            run('sleep 6 && mkdir -p /mnt/fixture && mount -o ro /dev/vdb /mnt/fixture && cd /mnt/fixture && sh ./guest-active.sh --disposable-qemu', 'WAN_DISPATCH', 110)
            send('poweroff')
            read_until(b'Power down', 20)
            assert vm.wait(10) == 0
        finally:
            if vm.poll() is None:
                vm.terminate()
                vm.wait(5)
