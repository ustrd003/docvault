"""Compare actual synthetic runs by semantic anchors; never require an exact filename."""
import hashlib,json,re,statistics,sys
from pathlib import Path
suite=json.loads(Path(__file__).with_name('fixtures.json').read_text())
assert suite['fictional'] and suite['schemaVersion']==1
before={r['fixture']['id']:r for r in map(json.loads,Path(sys.argv[1]).read_text().splitlines())}
after={r['fixture']['id']:r for r in map(json.loads,Path(sys.argv[2]).read_text().splitlines())}
expected={r['id'] for r in suite['cases']}
assert set(before)==set(after)==expected, 'Both actual runs must contain every case.'
months=r'january|february|march|april|may|june|july|august|september|october|november|december'
rows=[]
def measure(raw,fixture):
 run=raw['run'];name=run.get('filing',{}).get('filename','')
 missing=[g for g in fixture['requiredGroups'] if not any(term.lower() in name.lower() for term in g)]
 source='\n'.join(fixture['pages'])
 years=set(re.findall(r'\b(?:19|20|21)\d{2}\b',name))
 source_years=set(re.findall(r'\b(?:19|20|21)\d{2}\b',source))
 unsupported=sorted(years-source_years)
 sensitive=bool(re.search(r'PRIVATE[- _]DEMO',name,re.I))
 disputed=fixture['id']=='conflicting-dates' and bool(years or re.search(r'\b(?:'+months+r')\b',name,re.I))
 period=fixture.get('expectedDate')
 if fixture['id'].startswith('electric-'):
  month=fixture['requiredGroups'][-1][0]
  wrong_role=not (month.lower() in name.lower() or period in name)
 else: wrong_role=False
 return dict(filename=name,missingSemanticGroups=missing,unsupportedYears=unsupported,sensitiveIdentifier=sensitive,disputedDateSelected=disputed,
  wrongRecurringDateRole=wrong_role,readableSpaces='_' not in name,semanticPass=bool(name) and not any([missing,unsupported,sensitive,disputed,wrong_role]),
  requests=run['requestCount'],elapsedSeconds=raw['elapsedSeconds'],status=run['status'],analyzedPages=run.get('selectedPages',[]),
  refinementRequests=1 if run.get('filenameReview') else 0,refinementStatus=run.get('filenameReview',{}).get('status'),
  refinementSeconds=run.get('filenameReview',{}).get('durationSeconds'),qualityIssues=run.get('filenameAssessment',{}).get('issues',[]),
  billingPeriod=run.get('filing',{}).get('billingPeriod'),dateOmissionApplied=run.get('filenameReview',{}).get('dateOmissionApplied',False),
  rawModelFilename=run['chunks'][0].get('result',{}).get('filename') if run['chunks'] else None,
  refinementAlternatives=run.get('filenameReview',{}).get('alternatives',[]),
  sourceGenerationElapsedSeconds=raw.get('sourceGenerationElapsedSeconds',raw['elapsedSeconds']),revalidationSeconds=raw.get('revalidationSeconds',0))
for fixture in suite['cases']:
 key=fixture['id'];assert before[key]['fixture']['pages']==after[key]['fixture']['pages']==fixture['pages'], 'Input text changed.'
 digest=hashlib.sha256(json.dumps(fixture['pages'],ensure_ascii=False).encode()).hexdigest()
 rows.append(dict(id=key,category=fixture['category'],sourcePagesSHA256=digest,before=measure(before[key],fixture),after=measure(after[key],fixture)))
summary={}
for phase in ['before','after']:
 values=[r[phase] for r in rows]
 summary[phase]=dict(cases=len(values),semanticPasses=sum(r['semanticPass'] for r in values),readableNames=sum(r['readableSpaces'] for r in values),
  requests=sum(r['requests'] for r in values),refinementRequests=sum(r['refinementRequests'] for r in values),
  elapsedTotalSeconds=sum(r['elapsedSeconds'] for r in values),elapsedMedianSeconds=statistics.median(r['elapsedSeconds'] for r in values),
  elapsedMeanSeconds=statistics.mean(r['elapsedSeconds'] for r in values))
groups={}
for fixture in suite['cases']:
 if fixture.get('comparisonGroup'):groups.setdefault(fixture['comparisonGroup'],[]).append(fixture['id'])
comparisons={group:{phase:len({next(r for r in rows if r['id']==id)[phase]['filename'].casefold() for id in ids})==len(ids) for phase in ['before','after']} for group,ids in groups.items()}
output=dict(fictional=True,baselineCommit='6d88df2',criteria='Curated source-specific subject/purpose/date anchor groups, unsupported years, private identifiers and disputed dates; exact filename strings are not required.',
 limitations=['Word-level semantic checks and manual review are not a general factual-correctness proof.','Single sequential run per version on one machine, with other tests running; not a controlled speed benchmark.','Inputs are fictional extracted-page text; PDF/OCR/storage are covered separately by regressions.'],summary=summary,comparisonGroups=comparisons,results=rows)
omissions=sum(r['after']['dateOmissionApplied'] for r in rows)
output['validationDates']='2026-12-06 to 2026-12-07 America/Chicago'
output['finalSafeguard']=dict(description='Omit only a disputed recognizable date from otherwise source-supported AI wording; no replacement date, naming template or new generation request.',actualGenerationSemanticPasses=summary['after']['semanticPasses']-omissions,postValidationSemanticPasses=summary['after']['semanticPasses'],additionalGenerationRequests=0,generationDisabledRevalidationSeconds=sum(r['after']['revalidationSeconds'] for r in rows),actualGenerationElapsedTotalSeconds=sum(r['after']['sourceGenerationElapsedSeconds'] for r in rows))
output['summary']['after']['refinementGenerationSeconds']=sum(r['after']['refinementSeconds'] or 0 for r in rows)
Path(sys.argv[3]).write_text(json.dumps(output,indent=2,sort_keys=True)+'\n')
print(json.dumps(summary,indent=2));print('comparison groups',comparisons)
for r in rows:
 if not r['after']['semanticPass']:print('REVIEW',r['id'],r['after']['filename'],r['after']['missingSemanticGroups'])
