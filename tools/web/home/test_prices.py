#!/usr/bin/env python3
"""The prices of the public home page and those of the server must agree to the cent.

    python tools/web/home/test_prices.py

home.js repeats the formula with the seeded settings. The server's pricing, policy settings and economics
run here as they are; only Django around them is stubbed.
"""
import json
import re
import subprocess
import sys
import types
from datetime import datetime, timedelta
from decimal import Decimal
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
APPS = ROOT / 'backend/monolith/apps'
CITIES = json.loads((ROOT / 'tools/web/home/src/cities.json').read_text(encoding='utf-8'))


def module(name, **has):
    m = types.ModuleType(name)
    m.__path__ = []
    m.__dict__.update(has)
    sys.modules[name] = m
    return m


for name in ('apps', 'apps.core', 'apps.parcels', 'apps.matching', 'apps.routing'):
    module(name)
for name in ('django', 'django.db', 'django.utils'):
    module(name)
sys.modules['django.db'].migrations = types.SimpleNamespace(Migration=object, RunPython=lambda *a: None)
sys.modules['django.db.models'] = module('django.db.models', Max=None)
sys.modules['django.utils'].timezone = None
module('apps.core.models', BusinessSettingsVersion=object)
module('apps.parcels.models', DeliveryRequest=object)
module('apps.matching.policy', Phase2Policy=object)
source = (APPS / 'core/business_settings.py').read_text(encoding='utf-8')
start = source.index('def calculate_offer_economics')
economics = module('apps.core.business_settings')
exec('from __future__ import annotations\n' + source[start:source.index('\n\n\n', start) if '\n\n\n' in source[start:] else None], economics.__dict__)
geometry = module('apps.routing.geometry')
exec(compile((APPS / 'routing/geometry.py').read_text(encoding='utf-8'), 'geometry.py', 'exec'), geometry.__dict__)
real = module('apps.matching.pricing')
real.__package__ = 'apps.matching'
exec(compile((APPS / 'matching/pricing.py').read_text(encoding='utf-8'), 'pricing.py', 'exec'), real.__dict__)

seeds = module('seed4')
exec(compile((APPS / 'core/migrations/0004_seed_phase2_business_settings.py').read_text(encoding='utf-8'), 'seed4', 'exec'), seeds.__dict__)
divisor = int(re.search(r'VOLUMETRIC_DIVISOR = (\d+)', (APPS / 'core/migrations/0011_seed_volumetric_divisor_6000.py').read_text(encoding='utf-8'))[1])
said = seeds.PHASE2_POLICY['pricing']
# Later revisions must not have touched the inputs the page uses.
for file in sorted((APPS / 'core/migrations').glob('0*.py')):
    if file.name >= '0005':
        text = file.read_text(encoding='utf-8')
        for key in ('weight_rate_cents_per_kg', 'global_floor_cents', 'recommendation_multiplier_bps', 'reward_rounding_increment_cents'):
            for value in re.findall(rf'"{key}": ([\d_]+)', text):
                assert int(value) == said[key], (file.name, key)
        for value in re.findall(r'^\s+"commission_rate_bps": ([\d_]+)', text, re.M):
            assert int(value) == 2500, (file.name, 'commission')
        bands = [(m and int(m), int(b)) for m, b in re.findall(r'"max_meters": ([\d_]*)(?:None)?, "base_cents": ([\d_]+)', text)]
        assert not bands or [b for _, b in bands] == [b['base_cents'] for b in said['distance_bands']], (file.name, bands)

policy = types.SimpleNamespace(
    volumetric_divisor=Decimal(divisor), weight_increment_kg=Decimal(said['weight_increment_kg']),
    weight_rate_cents_per_kg=Decimal(said['weight_rate_cents_per_kg']), global_floor_cents=said['global_floor_cents'],
    recommendation_multiplier_bps=said['recommendation_multiplier_bps'], reward_rounding_increment_cents=said['reward_rounding_increment_cents'],
    detour_adjustment_cents_per_km=Decimal(said['detour_adjustment_cents_per_km']),
    distance_bands=[types.SimpleNamespace(**b) for b in said['distance_bands']],
    urgency_bands=[types.SimpleNamespace(max_slack_minutes=u['max_slack_minutes'], cents=u['cents']) for u in said['urgency_adjustments']],
    settings_version=types.SimpleNamespace(commission_rate_bps=2500, pricing_version='', version=0))


def server(a, b, kg):
    far = geometry.haversine_meters(*(geometry.GeoPoint(CITIES[c]['lat'], CITIES[c]['lon']) for c in (a, b)))
    now = datetime(2027, 1, 1)
    quote = real.calculate_pricing_quote(
        delivery_request=types.SimpleNamespace(actual_weight_kg=str(kg), length_cm=None, width_cm=None, height_cm=None, deadline_at=now + timedelta(days=10)),
        matched_distance_meters=far, matched_distance_method='', added_distance_meters=0, estimated_arrival_at=now, policy=policy)
    money = economics.calculate_offer_economics(quote.recommended_reward_eur_cents, policy.settings_version)
    return far, money['traveler_reward_minor'], money['platform_fee_minor'], money['sender_total_minor']


weights = [0.1, 0.4, 0.5, 0.7, 1, 1.3, 1.5, 2, 2.4, 3, 4, 5, 7, 10, 15, 20, 23]
# Every pair of cities at four weights, each pair at others than its neighbour; the reward steps repeat every 500 g.
cases = [(a, b, w) for i, a in enumerate(CITIES) for j, b in enumerate(CITIES) if a != b for w in {1.5, *weights[(i + j) % 5::5]}]
run = """const fs=require('fs'),vm=require('vm');const cases=JSON.parse(fs.readFileSync(0,'utf8'));const m={exports:{}};
vm.runInNewContext(fs.readFileSync(process.argv[1],'utf8'),{module:m,Math,String,Infinity});
console.log(JSON.stringify(cases.map(c=>{const p=m.exports.price(...c);return [p.reward,p.fee,p.total]})))"""
page = json.loads(subprocess.run(['node', '-e', run, str(ROOT / 'web/assets/home/home.js')], input=json.dumps(cases), capture_output=True, encoding='utf-8', check=True).stdout)
bands = set()
for case, js in zip(cases, page):
    far, *want = server(*case)
    assert want == js, (case, want, js)
    bands.add(next(b['base_cents'] for b in said['distance_bands'] if b['max_meters'] is None or far <= b['max_meters']))
assert len(bands) == len(said['distance_bands']), 'a distance band that no pair of cities reaches'
print(len(cases), 'prices agree: the home page and the server')
