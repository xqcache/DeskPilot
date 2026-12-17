from pathlib import Path
from reportlab.pdfgen import canvas
from pypdf import PdfReader
from zipfile import ZipFile,ZIP_DEFLATED
out=Path('Media/Promo')
pics=sorted((out/'PNG').glob('*.png'))
assert len(pics)==27
book=out/'DeskPilot-Review.pdf'
pdf=canvas.Canvas(str(book),pagesize=(1020,720),pageCompression=1)
pdf.setTitle('DeskPilot · 界面设计与点选窗口')
pdf.setCreator('DeskPilot Design Review')
pdf.setSubject('浅色界面设计预览 · 内容为示例。侧栏、标签和部分编辑入口支持页内跳转。')
def ref(page): return 'screen-%d'%page
def link(x,y,w,h,n):
 assert 0<=x<x+w<=1020 and 0<=y<y+h<=720
 pdf.linkRect('查看'+pics[n-1].stem[3:],ref(n),(x,720-y-h,x+w,720-y),relative=0,thickness=0)
for n,path in enumerate(pics,1):
 pdf.bookmarkPage(ref(n),fit='Fit')
 pdf.addOutlineEntry(path.stem.replace('-','   ',1),ref(n))
 pdf.drawImage(str(path),0,0,1020,720,mask='auto')
 if n<=14 or n==24:
  for i,y in enumerate([180,256,298,340,382,424,466,544,586,628]):
   if i+1!=n:link(12,y-19,189,38,i+1)
  link(882,13,105,32,15)
 if n==1:
  for i in range(6):link(248+i%2*377,330+i//2*116,361,102,i+2)
 if n==2:
  for i in (0,3,4):link(258,228+79*i,600,72,[17,17,17,18,19][i])
  link(935,246,38,38,24)
  link(851,126,133,38,17)
 if n==3:
  link(738,124,113,38,21)
  link(859,124,126,38,20)
  link(260,266,704,41,21)
  link(267,350,710,43,20)
  link(320,431,124,29,22)
  link(450,431,115,29,20)
 if n in [4,11,12,5,13,14]:
  m=n in [4,11,12]
  for x,x2,to in zip([248,312,402] if m else [248,336,440],[310,399,493] if m else [334,437,515],[4,11,12] if m else [5,13,14]):
   if n!=to:link(x,118,x2-x,41,to)
 if n==7: link(650,340,121,39,25)
 if n==25: link(536,149,406,476,26)
 if n==26:
  link(725,370,268,314,27)
  link(536,149,189,476,27)
 if n==27: link(725,370,268,314,15)
 if n==9:link(475,625,121,42,23)
 if n==15:
  link(493,256,106,36,25)
  link(330,105,355,53,16)
  link(654,53,44,46,8)
  link(330,630,124,36,9)
  for i in range(6):link(338+(i%2)*177,485+(i//2)*44,112,38,i+2)
 if n==16:link(313,43,394,108,15)
 if n in (17,18,19,20,21,22):
  h=[458,628,522,513,304,676][n-17]
  link(585,(720+h)/2-58,214,48,2 if n<20 else 3)
  if n<20:
   for i in range(3):
    if n!=17+i:link(345+111*i,(720-h)/2+197,111,37,17+i)
  if n==20:link(456,342,111,42,22)
  if n==22:link(678,259,111,42,20)
 if n==23:link(688,82,32,32,9)
 if n==24:link(778,282,192,43,17)
 pdf.showPage()
pdf.save()
reader=PdfReader(book)
assert len(reader.pages)==len(reader.outline)==27
ids={p.indirect_reference.idnum for p in reader.pages}
links=0
for p in reader.pages:
 for r in p.get('/Annots',[]):
  a=r.get_object()
  assert a['/Dest'][0].idnum in ids
  links+=1
print('Checked',len(ids),'pages,',links,'links')
with ZipFile(out/'DeskPilot-PNG.zip','w',ZIP_DEFLATED) as z:
 for path in pics:z.write(path,arcname='DeskPilot/'+path.name)
with ZipFile(out/'DeskPilot-PNG.zip') as z:assert z.testzip() is None
