"""Vigia transition adapter. No Living engine ownership or checkpoint access."""
import copy
import json
import subprocess

PRODUCER = 'vigia.incidents.v1'


def stage(state, transitions):
    """Stage only existing legacy transitions; commit as part of notify.json."""
    ledger = copy.deepcopy(state.get('living_adapter', {
        'version': 1, 'sequence': 0, 'incidents': {}, 'outbox': []}))
    if ledger.get('version') != 1 or type(ledger.get('sequence')) != int:
        raise ValueError('Invalid Vigia Living ledger')
    for transition in transitions:
        if transition['transition'] == 'reminder':
            continue
        incident = transition['incident']
        prior = ledger['incidents'].get(incident, {'generation': 0, 'stage': 'closed'})
        recovery = transition['transition'] == 'recovered'
        withdrawn = transition['transition'] == 'withdrawn'
        severity = transition['severity']
        if recovery or withdrawn:
            if prior['stage'] == 'closed':
                continue  # No Living episode was opened by this adapter.
            name = 'VIGIA_WITHDRAWN' if withdrawn else 'VIGIA_RECOVERED'
            next_stage = 'closed'
        else:
            if severity not in ('warning', 'critical'):
                continue
            if (prior['stage'] == severity and prior.get('revision')
                    and not transition.get('new_attention')):
                continue
            name = 'VIGIA_CRITICAL' if severity == 'critical' else 'VIGIA_WARNING'
            next_stage = severity
            if prior['stage'] == 'closed':
                prior = {'generation': prior['generation'] + 1,
                         'episode_id': 'vigia:' + incident + ':' + str(prior['generation'] + 1)}
        ledger['sequence'] += 1
        event = {'event': name, 'event_id': 'vigia-transition:' + str(ledger['sequence']),
                 'producer': PRODUCER, 'sequence': ledger['sequence'],
                 'episode_id': prior['episode_id']}
        if not (recovery or withdrawn):
            revision = prior.get('revision')
            if not revision or transition.get('new_attention'):
                revision = event['event_id']
            event['revision'] = revision
            prior = {**prior, 'revision': revision}
        ledger['incidents'][incident] = {**prior, 'stage': next_stage}
        ledger['outbox'].append(event)
    state['living_adapter'] = ledger


def flush(state, core_command, persist):
    """Ordered retry with stable IDs. One public semantic read per head attempt.

    An opening/escalation is confirmed by its stored episode event identity.
    Recovery is confirmed by absence of that episode, only after its earlier
    opening was confirmed and removed from this strictly ordered outbox.
    """
    ledger = state.get('living_adapter')
    if not ledger or not ledger['outbox']:
        return
    # Bounded work, no new timer/background poll. Remaining heads wait for next check.
    for _ in range(min(8, len(ledger['outbox']))):
        event = ledger['outbox'][0]
        result = core_command('--living-event', json.dumps(event))
        if result is None or result.returncode != 0:
            return
        result = core_command('--living-read')
        if result is None or result.returncode != 0:
            return
        snapshot = json.loads(result.stdout)
        if snapshot.get('version') != 1 or not isinstance(snapshot.get('episodes'), dict):
            return
        episode = snapshot['episodes'].get(event['episode_id'])
        if event['event'] in ('VIGIA_RECOVERED','VIGIA_WITHDRAWN'):
            confirmed = episode is None
        else:
            confirmed = bool(episode and episode.get('event', {}).get('event_id') == event['event_id'])
        if not confirmed:
            return
        ledger['outbox'].pop(0)
        persist(state)
