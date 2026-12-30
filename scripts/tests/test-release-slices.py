import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


SCRIPT = Path(__file__).resolve().parents[1] / 'release-slices.sh'


class SliceTests(unittest.TestCase):
    def command(self, *args, check=True):
        env = dict(os.environ, PATH=f'{self.root}:{os.environ["PATH"]}')
        return subprocess.run(args, cwd=self.root, text=True, check=check, env=env,
                              stdout=subprocess.PIPE, stderr=subprocess.PIPE)

    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        xcode = self.root / 'xcodebuild'
        xcode.write_text('#!/bin/sh\necho fixture\n')
        xcode.chmod(0o755)
        self.command('git', 'init', '-q')
        self.command('git', '-c', 'user.name=Fixture', '-c', 'user.email=test@example.invalid',
                     'commit', '--allow-empty', '-qm', 'fixture')
        (self.root / 'Package.resolved').write_text('first resolution')
        self.artifacts = self.root / '.build/artifacts'
        self.framework = self.artifacts / 'anyrec/whisper/whisper.xcframework/macos-arm64_x86_64/whisper.framework'
        self.framework.mkdir(parents=True)
        (self.framework / 'current').symlink_to('version')
        self.updater = self.artifacts / 'sparkle/Sparkle/bin/sign_update'
        self.updater.parent.mkdir(parents=True)
        self.updater.touch(mode=0o755)
        (self.root / 'main.c').write_text('int main(void) { return 0; }')

    def stage(self, arch, actual=None):
        binaries = self.root / arch
        binaries.mkdir()
        self.command('xcrun', 'clang', '-arch', actual or arch, 'main.c', '-o', binaries / 'anyrec')
        shutil.copy(binaries / 'anyrec', binaries / 'AnyRecBar')
        return self.command('bash', SCRIPT, 'stage', arch, binaries, check=False)

    def test_round_trip_preserves_both_products_and_framework_layout(self):
        fingerprint = self.command('bash', SCRIPT, 'fingerprint').stdout.strip()
        for arch in ['arm64', 'x86_64']:
            result = self.stage(arch)
            self.assertEqual(result.returncode, 0, result.stderr)
        shutil.rmtree(self.artifacts)
        (self.root / 'Package.resolved').unlink()
        result = self.command('bash', SCRIPT, 'assemble', fingerprint, check=False)
        self.assertEqual(result.returncode, 0, result.stderr)
        for product in ['anyrec', 'AnyRecBar']:
            binary = self.root / '.build/universal' / product
            self.assertEqual(set(self.command('lipo', '-archs', binary).stdout.split()), {'arm64', 'x86_64'})
            self.assertTrue(os.access(binary, os.X_OK))
        self.assertTrue((self.framework / 'current').is_symlink())
        self.assertTrue(os.access(self.updater, os.X_OK))

    def test_mismatched_slice_fails_before_packaging(self):
        fingerprint = self.command('bash', SCRIPT, 'fingerprint').stdout.strip()
        self.assertEqual(self.stage('arm64').returncode, 0)
        (self.root / 'Package.resolved').write_text('different resolution')
        self.assertEqual(self.stage('x86_64').returncode, 0)
        result = self.command('bash', SCRIPT, 'assemble', fingerprint, check=False)
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse((self.root / '.build/universal/anyrec').exists())

    def test_wrong_architecture_fails_before_upload(self):
        self.assertNotEqual(self.stage('x86_64', actual='arm64').returncode, 0)
        self.assertFalse((self.root / 'x86_64.tar').exists())


if __name__ == '__main__':
    unittest.main()
