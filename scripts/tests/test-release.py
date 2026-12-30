import hashlib
import os
import plistlib
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[2]


class ReleaseTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name)
        self.env = {key: value for key, value in os.environ.items()
                    if not key.startswith('ANYREC_')}

    def run_command(self, *args, cwd=None):
        return subprocess.run(args, cwd=cwd, env=self.env, text=True,
                              stdout=subprocess.PIPE, stderr=subprocess.PIPE)

    def git(self, *args):
        result = self.run_command('git', '-C', str(self.root), *args)
        self.assertEqual(result.returncode, 0, result.stderr)

    def version_fixture(self):
        scripts = self.root / 'scripts'
        scripts.mkdir()
        source = self.root / 'Sources/anyrec'
        source.mkdir(parents=True)
        (source / 'AnyRec.swift').write_text('version: "1.2.3",\n')
        return scripts

    def tag_fixture(self):
        self.version_fixture()
        shutil.copy(ROOT / 'scripts/release-tag.sh', self.root / 'scripts')
        self.git('init', '-q')
        self.git('config', 'user.name', 'Release Test')
        self.git('config', 'user.email', 'test@example.invalid')
        self.git('add', '.')
        self.git('commit', '-qm', 'fixture')
        self.git('tag', 'v1.2.3')

    def validate_tag(self, tag):
        return self.run_command('bash', str(self.root / 'scripts/release-tag.sh'), tag)

    def test_matching_tag(self):
        self.tag_fixture()
        self.assertEqual(self.validate_tag('v1.2.3').returncode, 0)

    def test_version_mismatch_and_invalid_input(self):
        self.tag_fixture()
        for tag in ['v1.2.4', 'v1.2.3-beta', 'main', 'v01.2.3', 'v1.2.3; exit 0']:
            with self.subTest(tag=tag):
                self.assertNotEqual(self.validate_tag(tag).returncode, 0)

    def test_tag_must_point_at_checkout(self):
        self.tag_fixture()
        self.git('commit', '--allow-empty', '-qm', 'another commit')
        self.assertNotEqual(self.validate_tag('v1.2.3').returncode, 0)

    def signing_fixture(self):
        self.env.update(PATH=f'{self.root}:{os.environ["PATH"]}',
                        ANYREC_SIGN_IDENTITY='Developer ID Application: Test',
                        ANYREC_REQUIRE_NOTARIZATION='1',
                        TEST_CALL_LOG=str(self.root / 'calls'))
        self.tool('security', 'echo "Developer ID Application: Test"\n')
        self.tool('xcrun', '''
echo "$*" >>"$TEST_CALL_LOG"
case "$1 $2" in
  'notarytool history') exit "${TEST_HISTORY_EXIT:-0}" ;;
  'notarytool submit')
    printf '{"status":"%s"}\\n' "${TEST_NOTARY_STATUS:-Accepted}"
    exit "${TEST_SUBMIT_EXIT:-0}" ;;
  'stapler staple') exit "${TEST_STAPLE_EXIT:-0}" ;;
esac
''')

    def tool(self, name, contents):
        path = self.root / name
        path.write_text('#!/bin/bash\n' + contents)
        path.chmod(0o700)

    def notarize(self):
        return self.run_command('bash', '-eu', '-c',
                                'source "$1"; notarize archive.zip AnyRec.app',
                                'test', str(ROOT / 'scripts/signing.sh'))

    def test_strict_signing_rejects_missing_identity_and_adhoc(self):
        self.signing_fixture()
        self.tool('security', 'exit 0\n')
        self.assertNotEqual(self.notarize().returncode, 0)
        self.env['ANYREC_SIGN_IDENTITY'] = '-'
        self.assertNotEqual(self.notarize().returncode, 0)

    def test_notarization_requires_accepted_status(self):
        self.signing_fixture()
        self.env['TEST_NOTARY_STATUS'] = 'Invalid'
        self.assertNotEqual(self.notarize().returncode, 0)
        self.assertNotIn('stapler', (self.root / 'calls').read_text())

    def test_notary_command_and_stapling_failures_propagate(self):
        self.signing_fixture()
        for key in ['TEST_HISTORY_EXIT', 'TEST_SUBMIT_EXIT', 'TEST_STAPLE_EXIT']:
            with self.subTest(key=key):
                self.env[key] = '1'
                self.assertNotEqual(self.notarize().returncode, 0)
                del self.env[key]

    def test_accepted_submission_staples_and_validates(self):
        self.signing_fixture()
        self.assertEqual(self.notarize().returncode, 0)
        log = (self.root / 'calls').read_text()
        self.assertIn('stapler staple AnyRec.app', log)
        self.assertIn('stapler validate AnyRec.app', log)

    def release_fixture(self):
        scripts = self.version_fixture()
        shutil.copy(ROOT / 'scripts/release.sh', scripts)
        (scripts / 'signing.sh').write_text(
            'SIGN_IDENTITY=test\nnotarize_archive() { return 0; }\n')
        (scripts / 'embed-whisper.sh').write_text('embed_whisper() { mkdir -p "$2"; }\n')
        (self.root / 'anyrec').write_text('fixture')
        self.env.update(PATH=f'{self.root}:{os.environ["PATH"]}',
                        TEST_BINARY_DIR=str(self.root), ANYREC_REQUIRE_NOTARIZATION='1')
        self.tool('swift', 'echo "$TEST_BINARY_DIR"\n')
        self.tool('codesign', 'exit 0\n')
        self.tool('ditto', 'touch "${@: -1}"\n')
        self.tool('lipo', 'exit 0\n')
        return scripts

    def test_release_preserves_app_bundle_failure_output(self):
        scripts = self.release_fixture()
        self.tool('scripts/bundle-app.sh', 'echo "app linker failure"\nexit 1\n')
        result = self.run_command('bash', str(scripts / 'release.sh'), '1.2.3')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('app linker failure', result.stdout + result.stderr)

    def test_release_overlaps_cli_notarization_and_checks_its_result(self):
        scripts = self.release_fixture()
        self.tool('scripts/bundle-app.sh', 'exit 0\n')
        self.tool('scripts/package-app.sh', 'touch "$2"\n')
        (scripts / 'signing.sh').write_text('''
SIGN_IDENTITY=test
notarize_archive() {
    for attempt in {1..100}; do
        if [[ -f dist/AnyRec-1.2.3.dmg ]]; then return "$TEST_RESULT"; fi
        sleep 0.05
    done
    return 2
}
''')
        for status in ['0', '1']:
            with self.subTest(status=status):
                self.env['TEST_RESULT'] = status
                result = self.run_command('bash', str(scripts / 'release.sh'), '1.2.3')
                self.assertEqual(result.returncode == 0, status == '0', result.stderr)
                self.assertEqual((self.root / 'dist/SHA256SUMS').exists(), status == '0')
                self.assertFalse((self.root / 'dist/cli-notarization.zip').exists())

    def test_bundle_sets_sdk_metadata_without_linker_overrides(self):
        scripts = self.version_fixture()
        resources = self.root / 'Resources'
        resources.mkdir()
        (resources / 'AppIcon.icns').touch()
        shutil.copy(ROOT / 'scripts/bundle-app.sh', scripts)
        (scripts / 'signing.sh').write_text('SIGN_IDENTITY=test\n')
        (scripts / 'embed-whisper.sh').write_text('embed_whisper() { return 0; }\n')
        (scripts / 'embed-sparkle.sh').write_text('embed_sparkle() { return 0; }\nsign_sparkle() { return 0; }\n')
        binary = self.root / 'AnyRecBar'
        fixture = self.root / 'main.c'
        fixture.write_text('int main(void) { return 0; }')
        built = self.run_command('xcrun', 'clang', '-arch', 'arm64', '-arch', 'x86_64',
                                 str(fixture), '-o', str(binary))
        self.assertEqual(built.returncode, 0, built.stderr)
        sdk = self.run_command('xcrun', '--sdk', 'macosx', '--show-sdk-version').stdout.strip()
        self.env.update(PATH=f'{self.root}:{os.environ["PATH"]}',
                        TEST_BINARY_DIR=str(self.root))
        self.tool('swift', '''
for arg in "$@"; do
    if [[ "$arg" == -platform_version ]]; then
        echo "clang: error: unknown argument: '-platform_version'" >&2
        exit 1
    fi
done
if [[ "$*" == *--show-bin-path* ]]; then echo "$TEST_BINARY_DIR"; fi
''')
        self.tool('codesign', 'exit 0\n')
        for configuration in ['debug', 'release']:
            with self.subTest(configuration=configuration):
                result = self.run_command('bash', str(scripts / 'bundle-app.sh'), configuration)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                app_binary = self.root / 'dist/AnyRec.app/Contents/MacOS/AnyRec'
                for architecture in ['arm64', 'x86_64']:
                    info = self.run_command('xcrun', 'vtool', '-arch', architecture,
                                            '-show-build', str(app_binary))
                    self.assertEqual(info.returncode, 0, info.stderr)
                    self.assertRegex(info.stdout, r'minos\s+15\.2')
                    self.assertIn(f'sdk {sdk}', info.stdout)

    def verification_fixture(self):
        scripts = self.root / 'scripts'
        scripts.mkdir()
        shutil.copy(ROOT / 'scripts/verify-release.sh', scripts)
        dist = self.root / 'dist'
        contents = dist / 'AnyRec.app/Contents'
        contents.mkdir(parents=True)
        (contents / 'Info.plist').write_bytes(plistlib.dumps({'CFBundleShortVersionString': '1.2.3'}))
        binary = self.root / 'bin/anyrec'
        binary.parent.mkdir()
        binary.write_text('#!/bin/bash\necho 1.2.3\n')
        binary.chmod(0o700)
        archive = dist / 'AnyRec-1.2.3.dmg'
        volume = self.root / 'installer'
        volume.mkdir()
        shutil.copytree(contents.parent, volume / 'AnyRec.app')
        icon = self.root / 'Resources/AppIcon.icns'
        icon.parent.mkdir()
        icon.write_bytes(b'icon fixture')
        bundled = volume / 'AnyRec.app/Contents/Resources'
        bundled.mkdir()
        shutil.copy(icon, bundled)
        (volume / '.DS_Store').write_bytes(b'layout fixture')
        (volume / 'Applications').symlink_to('/Applications')
        tarball = dist / 'anyrec-1.2.3-universal.tar.gz'
        self.assertEqual(self.run_command('hdiutil', 'create', '-quiet', '-volname', 'AnyRec Test',
                                          '-srcfolder', str(volume), str(archive)).returncode, 0)
        self.assertEqual(self.run_command('tar', '-czf', str(tarball), '-C',
                                          str(self.root), 'bin').returncode, 0)
        (dist / 'SHA256SUMS').write_text(''.join(
            f'{hashlib.sha256(p.read_bytes()).hexdigest()}  {p.name}\n' for p in [archive, tarball]))
        self.env.update(PATH=f'{self.root}:{os.environ["PATH"]}', ANYREC_REQUIRE_NOTARIZATION='1',
                        TEST_CALL_LOG=str(self.root / 'calls'))
        self.tool('lipo', 'exit 0\n')
        self.tool('xcrun', 'exit 0\n')
        self.tool('codesign', '''
echo "$*" >>"$TEST_CALL_LOG"
if [[ "$*" == *--check-notarization* ]]; then exit "${TEST_NOTARY_EXIT:-0}"; fi
''')
        self.tool('spctl', '''
if [[ "${@: -1}" != *.app && "$*" != *"--type open --context context:primary-signature"*.dmg ]]; then
    echo 'rejected (the code is valid but does not seem to be an app)' >&2
    exit 3
fi
''')

    def test_verifies_cli_notarization_without_assessing_it_as_an_app(self):
        self.verification_fixture()
        script = str(self.root / 'scripts/verify-release.sh')
        result = self.run_command('bash', script, '1.2.3')
        self.assertEqual(result.returncode, 0, result.stderr)
        calls = (self.root / 'calls').read_text()
        self.assertIn('--check-notarization -R=notarized', calls)
        self.env['TEST_NOTARY_EXIT'] = '3'
        self.assertNotEqual(self.run_command('bash', script, '1.2.3').returncode, 0)

    def test_missing_ci_secrets_stop_before_keychain_creation(self):
        result = self.run_command('bash', str(ROOT / 'scripts/ci-signing.sh'), 'check')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('Missing GitHub secret:', result.stderr)

    def test_ci_keychain_setup_and_cleanup_do_not_print_credentials(self):
        self.signing_fixture()
        self.env.update(RUNNER_TEMP=str(self.root), GITHUB_ENV=str(self.root / 'env'),
                        ANYREC_CERTIFICATE_BASE64='dGVz\ndA==',
                        ANYREC_CERTIFICATE_PASSWORD='synthetic-password',
                        ANYREC_NOTARY_KEY='-----BEGIN PRIVATE KEY-----\nsynthetic-private-key',
                        ANYREC_NOTARY_KEY_ID='X123456789',
                        ANYREC_NOTARY_ISSUER_ID='00000000-0000-0000-0000-000000000000')
        script = str(ROOT / 'scripts/ci-signing.sh')
        prepared = self.run_command('bash', script, 'prepare')
        self.assertEqual(prepared.returncode, 0, prepared.stderr)
        for secret in ['synthetic-password', 'synthetic-private-key', 'X123456789']:
            self.assertNotIn(secret, prepared.stdout + prepared.stderr)
        self.assertIn('ANYREC_NOTARY_PROFILE=anyrec-ci', (self.root / 'env').read_text())
        self.assertFalse((self.root / 'anyrec-signing/certificate.p12').exists())
        self.assertFalse((self.root / 'anyrec-signing/notary.p8').exists())
        self.assertEqual(self.run_command('bash', script, 'cleanup').returncode, 0)
        self.assertFalse((self.root / 'anyrec-signing').exists())

    def test_invalid_issuer_is_rejected_without_disclosing_its_value(self):
        self.env.update(ANYREC_CERTIFICATE_BASE64='dGVzdA==',
                        ANYREC_CERTIFICATE_PASSWORD='test', ANYREC_NOTARY_KEY='test',
                        ANYREC_NOTARY_KEY_ID='X123456789', ANYREC_NOTARY_ISSUER_ID='wrong-issuer')
        result = self.run_command('bash', str(ROOT / 'scripts/ci-signing.sh'), 'check')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('ANYREC_NOTARY_ISSUER_ID has an invalid format', result.stderr)
        self.assertNotIn('wrong-issuer', result.stdout + result.stderr)


if __name__ == '__main__':
    unittest.main()
