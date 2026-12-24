"""Check the 3.5 source package and optionally a local .xcarchive, without uploads."""
import json
from pathlib import Path
import plistlib
import subprocess
import sys
import xml.etree.ElementTree as ET

root = Path(__file__).resolve().parents[1]
project = root / 'AIS Lifestyle.xcodeproj'
phone = 'AIS Lifestyle'
watch = 'AIS Lifestyle Watch App'
models = {phone: ['SleepClassifier'], watch: ['ActivityClassifier', 'ActivityClassifierAccel']}


def check(condition, message):
    if not condition:
        raise SystemExit('FAIL: ' + message)


def plist(path):
    return plistlib.loads(path.read_bytes())


def manifest(bundle):
    data = plist(bundle / 'PrivacyInfo.xcprivacy')
    reasons = {x['NSPrivacyAccessedAPIType']: x['NSPrivacyAccessedAPITypeReasons']
               for x in data['NSPrivacyAccessedAPITypes']}
    check('CA92.1' in reasons.get('NSPrivacyAccessedAPICategoryUserDefaults', []), str(bundle))
    check(data['NSPrivacyTracking'] is False, 'Review tracking declaration in ' + str(bundle))


if sys.platform == 'darwin':
    data = json.loads(subprocess.check_output(['plutil','-convert','json','-o','-',str(project/'project.pbxproj')]))
else:
    from runpy import run_path
    helpers = run_path(str(Path(__file__).with_name("project reader.py")))
    read_project = helpers["read_project"]
    data = read_project(project / 'project.pbxproj')
    print('Portable project inspection only. Run plutil and xcodebuild on macOS.')
objects = data['objects']
targets = {objects[i]['name']: i for i in objects[data['rootObject']]['targets']}
check(set(targets) == {phone, watch, 'AISCoreTests'}, 'Missing or unexpected target')
scheme = ET.parse(project / 'xcshareddata/xcschemes/AIS Lifestyle.xcscheme')
for ref in scheme.findall('.//BuildableReference'):
    check(targets[ref.get('BlueprintName')] == ref.get('BlueprintIdentifier'), 'Broken scheme reference')
check(scheme.find('./TestAction/Testables/TestableReference[@skipped="NO"]/BuildableReference')
      .get('BlueprintIdentifier') == targets['AISCoreTests'], 'Unit tests disabled')
configs = {}
for name, ident in targets.items():
    t = objects[ident]
    ids = objects[t['buildConfigurationList']]['buildConfigurations']
    configs[name] = {objects[i]['name']: objects[i]['buildSettings'] for i in ids}
    check(set(configs[name]) == {'Debug', 'Release'}, 'Build configurations')
    phases = [objects[pid] for pid in t['buildPhases']]
    if name == 'AISCoreTests':
        phase = next(x for x in phases if x['isa'] == 'PBXSourcesBuildPhase')
        paths = {objects[objects[f]['fileRef']]['path'] for f in phase['files']}
        check(paths == {'Shared/ExerciseCore.swift', 'Shared/CareCore.swift',
                        'Tests/ReleaseTests.swift', 'AIS Lifestyle/PrivateSpaceStore.swift'}, 'Test sources')
        check(all((root / f).is_file() for f in paths), 'Missing test input')
        continue
    groups = {objects[i]['path'] for i in t['fileSystemSynchronizedGroups']}
    check(groups == {name, 'Shared'}, name + ' source membership')
    if name == phone:
        check(any(objects[d]['target'] == targets[watch] for d in t['dependencies']), 'Watch dependency')
        check(any(objects[bf]['fileRef'] == objects[targets[watch]]['productReference']
                  for ph in phases if ph['isa'] == 'PBXCopyFilesBuildPhase' for bf in ph['files']),
              'Missing embedded Watch product')
    manifest(root / name)
    for model in models[name]:
        check((root / name / (model + '.mlmodel')).stat().st_size > 100000, 'Missing model ' + model)
    for cfg in configs[name].values():
        check((cfg['MARKETING_VERSION'], cfg['CURRENT_PROJECT_VERSION']) == ('3.5', '14'), 'Version mismatch')
        target_key = 'WATCHOS_DEPLOYMENT_TARGET' if name == watch else 'IPHONEOS_DEPLOYMENT_TARGET'
        check(cfg.get(target_key) == '26.0', 'Review deployment target')
        if name == watch:
            check((root / cfg['SWIFT_OBJC_BRIDGING_HEADER']).exists(), 'Missing C header')
            check(cfg['INFOPLIST_KEY_NSMotionUsageDescription'], 'Missing motion reason')
            check(plist(root / cfg['INFOPLIST_FILE'])['WKBackgroundModes'] == ['physical-therapy'], 'Runtime')
for mode in ['Debug', 'Release']:
    check(configs[phone][mode]['PRODUCT_BUNDLE_IDENTIFIER'] ==
          configs[watch][mode]['INFOPLIST_KEY_WKCompanionAppBundleIdentifier'], 'Companion ID mismatch')
print('PASS: paired project, embedded Watch, test scheme, version, 3 models, C bridge and 2 source manifests.')

if len(sys.argv) > 1:
    apps = Path(sys.argv[1]) / 'Products/Applications'
    phones = list(apps.glob('*.app'))
    check(len(phones) == 1, 'Expected a single phone app under Products/Applications')
    watches = list((phones[0] / 'Watch').glob('*.app'))
    check(len(watches) == 1, 'Expected a single embedded Watch app')
    for name, bundle in [(phone, phones[0]), (watch, watches[0])]:
        meta = plist(bundle / 'Info.plist')
        check((meta['CFBundleShortVersionString'], meta['CFBundleVersion']) == ('3.5', '14'), 'Archive version')
        manifest(bundle)
        for model in models[name]:
            check(any(bundle.rglob(model + '.mlmodelc')), 'Missing compiled model ' + model)
    info = plist(watches[0] / 'Info.plist')
    check(info['WKCompanionAppBundleIdentifier'] == plist(phones[0] / 'Info.plist')['CFBundleIdentifier'],
          'Embedded app pairing mismatch')
    check(info.get('NSMotionUsageDescription') and 'physical-therapy' in info.get('WKBackgroundModes', []),
          'Embedded motion configuration')
    print('PASS: archive contents. Review signing, actual behavior and privacy disclosures separately.')
