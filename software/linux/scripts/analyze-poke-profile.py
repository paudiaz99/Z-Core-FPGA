#!/usr/bin/env python3
"""Validate recorded Pokémon/LCD profiles and write measured phase attribution."""
import argparse
import hashlib
import json
from pathlib import Path

def reports(path):
    result=[]
    case=None
    for line in path.read_text(errors='replace').replace('\r','\n').splitlines():
        if line.startswith('PROFILE_CASE_BEGIN='):case=line.split('=',1)[1]
        for tag in ('POKE_PROFILE','POKE_DRAW_PROFILE','LCD_PROFILE'):
            if line.startswith(tag+' '):
                result.append((tag,json.loads(line[len(tag)+1:]),case))
    return result

def summarize_phase_pmu(p):
    counters=p['phase_pmu'];totals=counters['totals'];exclusive=counters['exclusive']
    residual=counters['residual'];n=p['sampled_draws']
    if counters['scope']!='all_privilege_modes' or n<=0:
        raise ValueError('unsupported phase counter scope or sample count')
    for event,total in totals.items():
        values=[row[event] for row in exclusive.values()]+[residual[event]]
        if any(not isinstance(v,int) or v<0 for v in [total,*values]) or sum(values)!=total:
            raise ValueError('phase counter accounting mismatch: '+event)
    def row(name,raw):
        inst=raw['instructions'];cycles=raw['cycles']
        cached=raw['loads']+raw['stores']-raw['uncached']
        return dict(name=name,per_sampled_draw={k:v/n for k,v in raw.items()},
            cycles_share_percent=100*cycles/totals['cycles'] if totals['cycles'] else None,
            cpi=cycles/inst if inst else None,
            icache_events_per_1000_instructions=1000*raw['icache_misses']/inst if inst else None,
            branch_misses_per_1000_instructions=1000*raw['branch_misses']/inst if inst else None,
            dcache_events_per_1000_cached_requests=1000*raw['dcache_misses']/cached if cached>0 else None)
    return dict(scope=counters['scope'],totals=row('entire_sampled_renderer',totals),
        phases=[row(name,raw) for name,raw in sorted(exclusive.items(),key=lambda x:-x[1]['cycles'])],
        residual=row('probe_and_frame_residual',residual))

def summarize(tag,p):
    if tag=='POKE_PROFILE':
        if not p.get('valid'):raise ValueError('invalid completed-frame profile')
        n=p['measured_completed'];total=p['steady_span_ns']
        if n<=0 or total<=0:raise ValueError('no measured frames')
        values={k:v for k,v in p['phase_ns'].items() if v is not None}
        if sum(values.values())+p['unattributed_ns']!=p['frame_total_ns']:raise ValueError('phase accounting mismatch')
        if p['frame_total_ns']+p['between_frame_ns']!=total:raise ValueError('frame interval accounting mismatch')
        if any(p['phase_samples'][k]>n for k in values):raise ValueError('excess phase samples')
        values.update(unattributed=p['unattributed_ns'],between_frames=p['between_frame_ns'])
        return {'kind':tag,'samples':n,'mean_interval_ms':total/n/1e6,'fps':n*1e9/total,
            'phases':[{'name':k,'ms_per_frame':v/n/1e6,'percent':100*v/total} for k,v in sorted(values.items(),key=lambda x:-x[1])],
            'ideal_fps_if_phase_eliminated':{k:n*1e9/(total-v) for k,v in values.items() if total>v},'raw':p}
    if tag=='POKE_DRAW_PROFILE':
        if not p.get('valid') or not p.get('sampled_draws'):raise ValueError('invalid renderer profile')
        n=p['sampled_draws'];hz=p['ticks_per_second'];total=p['frame_ticks'];values=dict(p['exclusive_ticks'])
        if sum(values.values())+p['residual_ticks']!=total:raise ValueError('exclusive renderer accounting mismatch')
        values['probe_and_frame_residual']=p['residual_ticks']
        result={'kind':tag,'samples':n,'mean_render_ms':total/n/hz*1000,
            'phases':[{'name':k,'ms_per_sampled_render':v/n/hz*1000,'percent':100*v/total,
                'calls_per_sampled_render':p.get('calls',{}).get(k,0)/n} for k,v in sorted(values.items(),key=lambda x:-x[1])],
            'raw':p}
        if 'phase_pmu' in p:result['phase_pmu']=summarize_phase_pmu(p)
        return result
    n=p['frames']
    if not n or p.get('failed'):raise ValueError('empty or failed LCD timing profile')
    total=sum(p['phase_ns'].values())
    return {'kind':tag,'samples':n,'mean_driver_ms':total/n/1e6,
        'phases':[{'name':k,'ms_per_present':v/n/1e6,'percent':100*v/total} for k,v in sorted(p['phase_ns'].items(),key=lambda x:-x[1])], 'raw':p}

def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('input',type=Path,nargs='+');ap.add_argument('--output',type=Path,required=True)
    a=ap.parse_args();a.output.mkdir(parents=True,exist_ok=True)
    parsed=[]
    for path in a.input:
        for tag,p,case in reports(path):
            s=summarize(tag,p);s['case']=case;s['source']=str(path.resolve());s['source_sha256']=hashlib.sha256(path.read_bytes()).hexdigest();parsed.append(s)
    if not parsed:ap.error('no profile records found')
    (a.output/'summary.json').write_text(json.dumps(parsed,indent=2)+'\n')
    lines=['# Pokémon frame attribution','', 'All values below come from recorded profiles. Phase-elimination FPS values are theoretical ceilings; they are not measured optimizations.','']
    for s in parsed:
        lines += [f"## {Path(s['source']).name}: {s['kind']} ({s.get('case') or 'recorded session'})", '', f"Samples: {s['samples']}."]
        if 'fps' in s:lines += [f"Mean frame interval: {s['mean_interval_ms']:.3f} ms; {s['fps']:.3f} FPS."]
        lines+=['','| Phase | Mean ms | Share |','| --- | ---: | ---: |']
        for row in s['phases']:
            ms=next(v for k,v in row.items() if k.startswith('ms_per_'))
            lines.append(f"| {row['name']} | {ms:.3f} | {row['percent']:.2f}% |")
        if 'phase_pmu' in s:
            lines+=['','Counters cover all privilege modes within each sampled phase. Nested phases are exclusive. Probes add work; these counters do not measure stall cycles. I-cache events count retired instructions sourced from a refill, rather than conventional cache-line misses. D-cache event ratios use counted cached load/store requests.','',
                '| Phase | Cycles/draw | Instructions/draw | CPI | I-cache events / 1k instructions | Branch misses / 1k instructions | D-cache events / 1k cached requests |',
                '| --- | ---: | ---: | ---: | ---: | ---: | ---: |']
            def fmt(value):return '—' if value is None else f'{value:.2f}'
            for row in s['phase_pmu']['phases']:
                if not row['per_sampled_draw']['cycles']:continue
                values=[row['per_sampled_draw']['cycles'],row['per_sampled_draw']['instructions'],row['cpi'],row['icache_events_per_1000_instructions'],row['branch_misses_per_1000_instructions'],row['dcache_events_per_1000_cached_requests']]
                lines.append('| '+row['name']+' | '+' | '.join(fmt(v) for v in values)+' |')
        lines+=['']
    (a.output/'summary.md').write_text('\n'.join(lines)+'\n')
    print(a.output/'summary.md')
if __name__=='__main__':main()
