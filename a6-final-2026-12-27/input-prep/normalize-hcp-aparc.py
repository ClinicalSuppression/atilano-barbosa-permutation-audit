"""Timing-only input qualification: preserve original bytes and canonicalize header aliases.
No participant-level logs or exported values. This is a private derived input, not a change
to the reviewed statistical code. Re-run on original archive before production if approved.
"""
import pathlib, shutil, re, collections, math, sys, os
source,target=map(pathlib.Path,sys.argv[1:3])
target.mkdir(mode=0o700,exist_ok=False)
aliases={'MeanThickness':('ThickAvg','mm'),'WhiteSurfArea':('SurfArea','mm^2')}
counts=collections.Counter()
for p in sorted(source.rglob('*.stats')):
 dest=target/p.relative_to(source)
 dest.parent.mkdir(mode=0o700,parents=True,exist_ok=True)
 if p.name=='aseg.stats':
  shutil.copyfile(p,dest);counts['unchanged_aseg']+=1;continue
 assert p.name in ('lh.aparc.stats','rh.aparc.stats')
 raw=p.read_bytes()
 lines=raw.decode('utf-8',errors='strict').splitlines(keepends=True)
 mapped=collections.Counter()
 for line in list(lines):
  if not line.startswith('# Measure '):continue
  f=[v.strip() for v in line[10:].split(',')]
  if len(f)!=5 or f[0]!='Cortex' or f[1] not in aliases:continue
  key,unit=aliases[f[1]]
  assert f[4]==unit and math.isfinite(float(f[3])) and float(f[3])>0
  assert not any(x.startswith('# Measure '+key+',') for x in lines)
  # Exactly the source text value/unit; canonical token is only a format alias.
  lines.append(f'\n# Measure {key}, {f[2]}, {f[3]}, {f[4]}\n')
  mapped[key]+=1;counts[key]+=1
 assert mapped=={'ThickAvg':1,'SurfArea':1}
 dest.write_bytes(''.join(lines).encode())
 assert dest.read_bytes().startswith(raw)
assert counts=={'unchanged_aseg':1113,'ThickAvg':2226,'SurfArea':2226},counts
print('Qualified aliases: 2226 MeanThickness -> ThickAvg (mm); 2226 WhiteSurfArea -> SurfArea (mm^2); 1113 aseg files unchanged. All original bytes, numerical text and units preserved.')
