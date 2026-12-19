from reportlab.pdfgen import canvas
from reportlab.platypus import Paragraph
from reportlab.lib.styles import ParagraphStyle
from reportlab.lib.colors import HexColor
from pypdf import PdfReader
from pathlib import Path
import re

OUT=Path('output/pdf/Bhushan_Patil_DotNet_Resume.pdf')
src=PdfReader('resume-source.pdf')
text=src.pages[0].extract_text().replace('\u2022', '-').replace('\u2014','-').replace('\u2013','-')
lines=text.splitlines()
sections=['PROFILE SUMMARY','WHAT I BRING TO AN EARLY-STAGE TEAM','PROFESSIONAL EXPERIENCE','INDEPENDENT FULL-STACK DELIVERY','TECHNICAL SKILLS','EDUCATION & CERTIFICATIONS']
chunks={}
for i,s in enumerate(sections):
    start=lines.index(s)+1
    end=lines.index(sections[i+1]) if i+1<len(sections) else len(lines)
    chunks[s]='\n'.join(lines[start:end])

def flat(s): return re.sub(r'\s+',' ',s).strip()
def bullets(s): return [flat(x) for x in s.split('\n- ')[1:]]
def splitbul(s):
    # Source bullet glyphs extract as replacement characters, normalized above.
    parts=re.split(r'(?:^|\n)- ',s)
    return flat(parts[0]),[flat(p) for p in parts[1:]]

teal=HexColor('#1f4e5c'); ink=HexColor('#333333'); gray=HexColor('#595959')
c=canvas.Canvas(str(OUT),pagesize=(612,792))
c.setTitle('Bhushan Patil - .NET Resume')
c.setAuthor('Bhushan Patil')
left=42.6; right=569.4; y=755.25
style=ParagraphStyle('body',fontName='Helvetica',fontSize=9,leading=10.4,textColor=ink)
def para(txt,x=left,width=None,after=0):
    global y
    p=Paragraph(txt,style); w,h=p.wrap(width or right-x,800)
    p.drawOn(c,x,y-h+2); y-=h+after
def bullet(txt,after=2.2):
    global y
    c.setFillColor(teal); c.setFont('Helvetica',9); c.drawString(50.6,y-7,'\u2022')
    # Highlight existing bullet labels only.
    if ': ' in txt and not txt.startswith('Technical Certification'):
        label,rest=txt.split(': ',1); txt='<b>'+label+':</b> '+rest
    para(txt,60.6,after=after)
def section(title):
    global y
    y-=10.5
    c.setFillColor(teal); c.setFont('Helvetica-Bold',10.5); c.drawString(left,y,title)
    c.setStrokeColor(teal); c.setLineWidth(.5); c.line(left,y-4,right,y-4)
    y-=13.4
def role(label,date):
    global y
    c.setFillColor(ink); c.setFont('Helvetica-Bold',10); c.drawString(left,y,label)
    c.setFont('Helvetica-Oblique',9); c.setFillColor(gray); c.drawRightString(493.5,y,date); y-=13

c.setFillColor(teal); c.setFont('Helvetica-Bold',20); c.drawString(left,y,'BHUSHAN PATIL'); y-=15.05
c.setFillColor(ink); c.setFont('Helvetica-Bold',11); c.drawString(left,y,'Software Engineer (Full Stack)  |  End-to-End Product Builder'); y-=13.8
contact='Jalgaon, Maharashtra, India  |  8551064926  |  bhushanpatil8551@gmail.com  |  '
c.setFont('Helvetica',9); c.setFillColor(gray); c.drawString(left,y,contact)
x=left+c.stringWidth(contact,'Helvetica',9)
links=[('LinkedIn','https://www.linkedin.com/in/bhushan-patil-48207b1bb'),('GitHub','https://github.com/BhushanIPatil')]
for j,(label,url) in enumerate(links):
    if j:
        c.setFillColor(gray); c.drawString(x,y,'  |  '); x+=c.stringWidth('  |  ','Helvetica',9)
    c.setFillColor(teal); c.drawString(x,y,label); w=c.stringWidth(label,'Helvetica',9)
    c.linkURL(url,(x,y-2,x+w,y+9),relative=0,thickness=0); x+=w
y-=12
url='https://bhushaninfo.netlify.app/'
c.setFillColor(gray); c.drawString(left,y,'Portfolio: ')
x=left+c.stringWidth('Portfolio: ','Helvetica',9)
c.setFillColor(teal); c.drawString(x,y,url); c.linkURL(url,(x,y-2,x+c.stringWidth(url,'Helvetica',9),y+9),relative=0,thickness=0)
c.setLineWidth(1); c.setStrokeColor(teal); c.line(left,y-7,right,y-7); y-=11

section(sections[0])
summary=flat(chunks[sections[0]])
summary=summary.replace('Full stack engineer who','Full stack engineer with 2.6 years of experience who')
summary=summary.replace('a Python / React (Vite) / MS SQL Server stack','a .NET / React (Vite) / MS SQL Server stack')
para(summary,after=1)

section(sections[1])
_,items=splitbul(chunks[sections[1]])
for b in items: bullet(b.replace('Python, C#/.NET, and React (Vite)','C#/.NET and React (Vite)'))

section(sections[2])
pre,items=splitbul(chunks[sections[2]])
role('Software Engineer - AlongX Software, Hyderabad, India','May 2024 - Present')
for b in items: bullet(b)

section(sections[3])
pre,items=splitbul(chunks[sections[3]])
para(pre,after=2.2)
for b in items: bullet(b.replace('APIs in Python,','APIs,'))

section(sections[4])
_,items=splitbul(chunks[sections[4]])
for b in items:
    b=b.replace('C#, Python, JavaScript','C#, JavaScript')
    b=b.replace(', Python (application & API development)','')
    b=b.replace('; working knowledge of Angular','')
    bullet(b)

section(sections[5])
role('CDAC Mumbai - PG Diploma, IT (CDAC)','March 2024')
y-=3
role('NMKCE, Jalgaon - B.Tech, Mechanical Engineering (CGPA 8.23)','2021 - 2023')
y-=3
role('SGDCOE, Jalgaon - Diploma, Automobile Engineering (83.24%)','2019 - 2020')
_,items=splitbul(chunks[sections[5]])
for b in items: bullet(b)
assert y>15, f'Content overflow: {y}'
c.save()
check=PdfReader(OUT)
t=check.pages[0].extract_text()
assert len(check.pages)==1
assert 'Python' not in t and 'Angular' not in t
assert '2.6 years of experience' in t and url in t
assert len(check.pages[0]['/Annots'])==3
print('Created',OUT,'; final content baseline',y)
print(t)
