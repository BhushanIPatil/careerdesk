from pathlib import Path
import re
from xml.sax.saxutils import escape
from pypdf import PdfReader
from reportlab.platypus import SimpleDocTemplate, Paragraph, Spacer, PageBreak, Table, TableStyle, HRFlowable, KeepTogether
from reportlab.lib.styles import ParagraphStyle
from reportlab.lib.colors import HexColor

source=PdfReader('tmp/pdfs/playapp-source.pdf')
raw='\n'.join(p.extract_text() for p in source.pages)
raw=raw.replace('\u2014','-').replace('\u2013','-')
titles=['PROFILE SUMMARY','KEY STRENGTHS: WHAT I BRING TO AN EARLY-STAGE TEAM','PROFESSIONAL EXPERIENCE','FEATURED PROJECT: DAYWISE, ANDROID APP LIVE ON GOOGLE PLAY','INDEPENDENT FULL-STACK DELIVERY','TECHNICAL SKILLS','EDUCATION & CERTIFICATIONS']
lines=raw.splitlines()
chunks={}
for i,title in enumerate(titles):
    start=lines.index(title)+1
    stop=lines.index(titles[i+1]) if i+1<len(titles) else len(lines)
    chunks[title]='\n'.join(lines[start:stop])
def flat(s): return re.sub(r'\s+',' ',s).strip()
def parts(s):
    p=re.split(r'(?:^|\n)\u2022 ',s)
    return flat(p[0]),[flat(x) for x in p[1:]]

teal=HexColor('#1f4e5c'); ink=HexColor('#262626')
body=ParagraphStyle('body',fontName='Helvetica',fontSize=9.5,leading=12,textColor=ink,spaceAfter=4)
bullet_style=ParagraphStyle('bullet',parent=body,leftIndent=18,firstLineIndent=0,bulletIndent=6,spaceAfter=4)
heading_style=ParagraphStyle('heading',fontName='Helvetica-Bold',fontSize=10.5,leading=13,textColor=teal,spaceBefore=9,spaceAfter=2,keepWithNext=True)
role_style=ParagraphStyle('role',parent=body,fontName='Helvetica-Bold',fontSize=9.6,spaceAfter=3)
date_style=ParagraphStyle('date',parent=body,fontName='Helvetica-Oblique',alignment=2,textColor=HexColor('#595959'),spaceAfter=3)
story=[]
def p(s): return Paragraph(escape(s),body)
def section(s):
    story.append(Paragraph(escape(s),heading_style))
    story.append(HRFlowable(width='100%',thickness=.5,color=teal,spaceAfter=5))
def bullet(s, bold_label=True):
    markup=escape(s)
    if bold_label and ': ' in s and not s.startswith('Technical Certification'):
        label,rest=s.split(': ',1); markup='<b>'+escape(label)+':</b> '+escape(rest)
    story.append(Paragraph(markup,bullet_style,bulletText='\u2022'))
def role(label,date):
    t=Table([[Paragraph(escape(label),role_style),Paragraph(escape(date),date_style)]],colWidths=[406.8,108])
    t.setStyle(TableStyle([('VALIGN',(0,0),(-1,-1),'TOP'),('LEFTPADDING',(0,0),(-1,-1),0),('RIGHTPADDING',(0,0),(-1,-1),0),('TOPPADDING',(0,0),(-1,-1),0),('BOTTOMPADDING',(0,0),(-1,-1),0)]))
    story.append(t)

story.append(Paragraph('BHUSHAN PATIL',ParagraphStyle('name',fontName='Helvetica-Bold',fontSize=20,leading=24,textColor=teal,spaceAfter=2)))
story.append(Paragraph('Full Stack Software Engineer  |  .NET, Python, React &amp; Azure',ParagraphStyle('subtitle',parent=body,fontName='Helvetica-Bold',fontSize=10.5,leading=13,spaceAfter=3)))
contact='Jalgaon, Maharashtra, India  |  8551064926  |  bhushanpatil8551@gmail.com  |  <link href="https://www.linkedin.com/in/bhushan-patil-48207b1bb" color="#1f4e5c"><u>LinkedIn</u></link>  |  <link href="https://github.com/BhushanIPatil" color="#1f4e5c"><u>GitHub</u></link>'
story.append(Paragraph(contact,ParagraphStyle('contact',parent=body,fontSize=9,leading=11,textColor=HexColor('#595959'),spaceAfter=6)))
story.append(HRFlowable(width='100%',thickness=1.3,color=teal,spaceAfter=1))
section(titles[0])
summary=flat(chunks[titles[0]])
old='Built and published DayWise: Income Expense, an Android app with a local on-device database that is live on the Google Play Store with real users, plus three end-to-end web applications on Python, React (Vite) and MS SQL Server deployed on Azure.'
assert old in summary
summary=summary.replace(old,'Built three end-to-end web applications on Python, React (Vite) and MS SQL Server deployed on Azure.')
story.append(p(summary))
section(titles[1])
_,items=parts(chunks[titles[1]])
for s in items:
    if s.startswith('Quick learner:'):
        s='Quick learner: picks up new technology very fast.'
    s=s.replace('C#/.NET, Python, React (Vite) and Android.','C#/.NET, Python and React (Vite).')
    if s.startswith('Web, mobile and cloud delivery:'):
        s='Web and cloud delivery: deployed web applications on Azure App Services with Azure SQL Database.'
    bullet(s)
section(titles[2])
_,items=parts(chunks[titles[2]])
role('Software Engineer - AlongX Software, Hyderabad, India','May 2024 - Present')
for s in items: bullet(s,False)
story.append(PageBreak())
section(titles[4])
pre,items=parts(chunks[titles[4]])
story.append(p(pre))
for s in items: bullet(s)
section(titles[5])
_,items=parts(chunks[titles[5]])
for s in items:
    if not s.startswith('Mobile:'): bullet(s)
section(titles[6])
role('CDAC Mumbai - PG Diploma, IT (CDAC)','March 2024')
role('NMKCE, Jalgaon - B.Tech, Mechanical Engineering (CGPA 8.23)','2021 - 2023')
role('SGDCOE, Jalgaon - Diploma, Automobile Engineering (83.24%)','2019 - 2020')
_,items=parts(chunks[titles[6]])
for s in items: bullet(s)
out=Path('output/pdf/Bhushan_Patil_Resume_No_Mobile.pdf')
SimpleDocTemplate(str(out),pagesize=(612,792),leftMargin=42.6,rightMargin=42.6,topMargin=39,bottomMargin=35,title='Bhushan Patil - Full Stack Software Engineer',author='Bhushan Patil').build(story)
final=PdfReader(out)
t='\n'.join(x.extract_text() for x in final.pages)
for term in ['android','daywise','google play','play store','play.google','mobile','on-device','local-first']:
    assert not re.search(r'\b'+re.escape(term)+r'\b',t.lower()),term
assert len(final.pages)==2
links=[a.get_object().get('/A',{}).get('/URI','') for pg in final.pages for a in pg.get('/Annots',[])]
assert len(links)==2 and all('play.google' not in x for x in links)
print('Verified:',out,'- 2 pages; no mobile content or Play Store links.')
