import re
from xml.sax.saxutils import escape
from pypdf import PdfReader
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.pdfgen import canvas
from reportlab.platypus import Paragraph
from reportlab.lib.styles import ParagraphStyle
from reportlab.lib.colors import HexColor
from reportlab.lib.pagesizes import A4

pdfmetrics.registerFont(TTFont('ResumeArial','C:/Windows/Fonts/arial.ttf'))
pdfmetrics.registerFont(TTFont('ResumeArialBold','C:/Windows/Fonts/arialbd.ttf'))
pdfmetrics.registerFontFamily('ResumeArial',normal='ResumeArial',bold='ResumeArialBold')
src=PdfReader('tmp/pdfs/dotnet-format-source.pdf')
raw=src.pages[0].extract_text()
titles=['PROFILE SUMMARY','WHAT I BRING TO AN EARLY-STAGE TEAM','PROFESSIONAL EXPERIENCE','INDEPENDENT FULL-STACK DELIVERY','TECHNICAL SKILLS','EDUCATION & CERTIFICATIONS']
lines=raw.splitlines()
chunks={}
for i,title in enumerate(titles):
    start=lines.index(title)+1
    stop=lines.index(titles[i+1]) if i+1<len(titles) else len(lines)
    chunks[title]='\n'.join(lines[start:stop])
def flat(s): return re.sub(r'\s+',' ',s).strip()
def parts(s):
    values=s.split('\x7f')
    return flat(values[0]),[flat(x) for x in values[1:] if flat(x)]

out='output/pdf/Bhushan_Patil_DotNet_Formatted.pdf'
c=canvas.Canvas(out,pagesize=A4)
c.setTitle('Bhushan Patil - .NET Resume'); c.setAuthor('Bhushan Patil')
W,H=A4; left=35; right=W-35; y=H-31
teal=HexColor('#1f4e5c'); ink=HexColor('#303030'); gray=HexColor('#595959')
body=ParagraphStyle('body',fontName='ResumeArial',fontSize=9.1,leading=10.8,textColor=ink)
def para(s,x=left,gap=0,boldlabel=False):
    global y
    markup=escape(s)
    if boldlabel and ': ' in s:
        label,rest=s.split(': ',1); markup='<b>'+escape(label)+':</b> '+escape(rest)
    p=Paragraph(markup,body); _,height=p.wrap(right-x,1000)
    p.drawOn(c,x,y-height); y-=height+gap
def bullet(s,boldlabel=True):
    global y
    c.setFillColor(teal); c.circle(left+5,y-6.9,1.15,stroke=0,fill=1)
    para(s,left+14,gap=1.5,boldlabel=boldlabel)
def section(s):
    global y
    y-=7
    c.setFont('ResumeArialBold',10.3); c.setFillColor(teal)
    c.drawString(left,y-10.3,s); y-=14.2
    c.setStrokeColor(teal); c.setLineWidth(.45); c.line(left,y,right,y)
    y-=6
def role(label,date):
    global y
    c.setFont('ResumeArialBold',9.3); c.setFillColor(ink); c.drawString(left,y-9.3,label)
    c.setFont('ResumeArial',9); c.setFillColor(gray); c.drawRightString(right,y-9.3,date)
    y-=15

c.setFont('ResumeArialBold',21); c.setFillColor(teal); c.drawString(left,y-21,'BHUSHAN PATIL'); y-=28
c.setFont('ResumeArialBold',10.4); c.setFillColor(ink)
c.drawString(left,y-10.4,'Software Engineer (Full Stack)  |  End-to-End Product Builder'); y-=17
c.setFont('ResumeArial',8.8); c.setFillColor(gray)
contact='Jalgaon, Maharashtra, India  |  8551064926  |  bhushanpatil8551@gmail.com  |  '
c.drawString(left,y-8.8,contact); x=left+c.stringWidth(contact,'ResumeArial',8.8)
for i,(label,url) in enumerate([('LinkedIn','https://www.linkedin.com/in/bhushan-patil-48207b1bb'),('GitHub','https://github.com/BhushanIPatil')]):
    if i:
        c.setFillColor(gray); c.drawString(x,y-8.8,'  |  '); x+=c.stringWidth('  |  ','ResumeArial',8.8)
    c.setFillColor(teal); c.drawString(x,y-8.8,label); width=c.stringWidth(label,'ResumeArial',8.8)
    c.linkURL(url,(x,y-10,x+width,y+1),relative=0,thickness=0); x+=width
y-=13
c.setFillColor(gray); c.drawString(left,y-8.8,'Portfolio: ')
x=left+c.stringWidth('Portfolio: ','ResumeArial',8.8); url='https://bhushaninfo.netlify.app/'
c.setFillColor(teal); c.drawString(x,y-8.8,url)
c.linkURL(url,(x,y-10,x+c.stringWidth(url,'ResumeArial',8.8),y+1),relative=0,thickness=0)
y-=17
c.setStrokeColor(teal); c.setLineWidth(1); c.line(left,y,right,y)

section(titles[0]); para(flat(chunks[titles[0]]))
section(titles[1])
_,items=parts(chunks[titles[1]])
for s in items: bullet(s)
section(titles[2])
pre,items=parts(chunks[titles[2]])
role('Software Engineer - AlongX Software, Hyderabad, India','May 2024 - Present')
for s in items: bullet(s,False)
section(titles[3])
pre,items=parts(chunks[titles[3]])
para(pre,gap=3)
for s in items: bullet(s)
section(titles[4])
_,items=parts(chunks[titles[4]])
for s in items: bullet(s)
section(titles[5])
role('CDAC Mumbai - PG Diploma, IT (CDAC)','March 2024')
role('NMKCE, Jalgaon - B.Tech, Mechanical Engineering (CGPA 8.23)','2021 - 2023')
role('SGDCOE, Jalgaon - Diploma, Automobile Engineering (83.24%)','2019 - 2020')
_,items=parts(chunks[titles[5]])
for s in items: bullet(s,False)
assert y>=22,f'Overflow: bottom={y}'
c.save()
final=PdfReader(out)
def normalize(s): return re.sub(r'\s+','',s.replace('\x7f','').replace('\u2022',''))
assert len(final.pages)==1
assert normalize(raw)==normalize(final.pages[0].extract_text()),'Content changed'
assert len(final.pages[0]['/Annots'])==3
print('Verified: one page, exact wording preserved, 3 links; bottom margin:',round(y,1))
