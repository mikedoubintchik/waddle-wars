#!/usr/bin/env python3
"""Check marketing run coverage; validate evidence presence, not its truth."""
import json
import sys


def validate(run):
    errors = []
    for name in ('inbox', 'promotion', 'youtube', 'participation'):
        section = run.get(name, {})
        status = section.get('status')
        if status not in ('complete', 'blocked', 'not_due', 'incomplete'):
            errors.append(f'{name}: missing valid status')
        for field in ('evidence', 'actions', 'next_action'):
            if field not in section or (field != 'actions' and not section[field]):
                errors.append(f'{name}: missing {field}')
        if status in ('blocked', 'incomplete'):
            errors.append(f'{name}: {status}')
        if name == 'promotion':
            candidates = section.get('candidates', [])
            if status != 'complete':
                errors.append('promotion: opportunity evaluation required every run')
            if len(candidates) < 2:
                errors.append('promotion: fewer than two researched candidates')
            for candidate in candidates:
                for field in ('community', 'source_urls', 'checked_at', 'eligibility_evidence', 'decision', 'next_action'):
                    if not candidate.get(field):
                        errors.append(f'promotion candidate: missing {field}')
    return errors


if __name__ == '__main__':
    errors = validate(json.load(open(sys.argv[1])))
    print('\n'.join(errors) if errors else 'PASS: four workstreams have completion evidence')
    sys.exit(bool(errors))
