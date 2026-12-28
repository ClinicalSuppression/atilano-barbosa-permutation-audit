"""Independent format/units and exact per-row metric check. Prints only aggregate counts."""
import pathlib,csv,math,sys,hashlib,collections
src,cache=map(pathlib.Path,sys.argv[1:3])
cols=['subcort_gm_icv','cort_wm_icv','thalamus_l_icv','caudate_l_icv','caudate_r_icv','choroid_l_icv','mean_thickness','total_area']
def measures(path):
 out={}
 for line in path.read_text().splitlines():
  if line.startswith('# Measure '):
   f=[v.strip() for v in line[10:].split(',')]
   if len(f)>=4: 
    key=(f[0],f[1]);assert key not in out
    out[key]=(float(f[-2]),f[-1])
 return out
def get(h,first,unit,second=None):
 matches=[v for (a,b),v in h.items() if a==first and (second is None or b==second)]
 assert len(matches)==1 and matches[0][1]==unit and math.isfinite(matches[0][0])
 return matches[0][0]
seen=set()
with cache.open() as f:
 rd=csv.DictReader(f);assert rd.fieldnames==['subject']+cols
 for row in rd:
  sid=row['subject'];assert sid not in seen;seen.add(sid)
  p=src/sid/'T1w'/sid/'stats';h=measures(p/'aseg.stats')
  icv=get(h,'EstimatedTotalIntraCranialVol','mm^3');assert icv>0
  sg=get(h,'SubCortGray','mm^3');wm=get(h,'CorticalWhiteMatter','mm^3')
  structures=collections.defaultdict(list)
  for ln in (p/'aseg.stats').read_text().splitlines():
   if ln and not ln.startswith('#'):
    t=ln.split()
    if len(t)>=5:structures[t[4].casefold()].append(float(t[3]))
  def struct(*names):
   v=[x for n in names for x in structures[n.casefold()]];assert len(v)==1 and math.isfinite(v[0]);return v[0]
  values=[sg/icv,wm/icv,struct('Left-Thalamus','Left-Thalamus-Proper')/icv,struct('Left-Caudate')/icv,struct('Right-Caudate')/icv,struct('Left-Choroid-Plexus')/icv]
  assert all(0<=v<=1 for v in values)
  hemis=[measures(p/f'{h}.aparc.stats') for h in ('lh','rh')]
  thick=[get(h,'Cortex','mm','MeanThickness') for h in hemis]
  area=[get(h,'Cortex','mm^2','WhiteSurfArea') for h in hemis]
  assert all(v>0 for v in thick+area)
  values.extend([sum(thick)/2,sum(area)])
  for k,v in zip(cols,values):assert math.isclose(float(row[k]),v,rel_tol=1e-13,abs_tol=1e-13)
assert len(seen)==1113 and seen=={p.name for p in src.iterdir() if p.is_dir()}
print('PASS: independently compared all 8,904 metric values with the original canonical source and units; 1,113 subjects, 8 eligible pools, no missingness, no duplicates.')
