import re
import sys
from pypdf import PdfReader, PdfWriter
from pypdf.generic import ContentStream, ByteStringObject, NameObject, FloatObject, NumberObject
from pypdf.annotations import Link

source='output/pdf/Bhushan_Patil_DotNet_PY_2_6_Years.pdf'
out='output/pdf/Bhushan_Patil_DotNet_PY_2_6_Years_Portfolio.pdf'
start=436.85; baseline=726.4; blue=.36078431; contact_gray=.34901961
if len(sys.argv)>1:
    source,out=sys.argv[1:3]
    start,baseline=map(float,sys.argv[3:5])
    blue=.3725490196; contact_gray=.4
writer=PdfWriter(clone_from=source)
page=writer.pages[0]
font=page['/Resources']['/Font']['/F2'].get_object()
cmap=font['/ToUnicode'].get_object().get_data().decode()
mapping={chr(int(b,16)):int(a,16) for a,b in re.findall(r'<([0-9A-F]{2})>\s*<([0-9A-F]{4})>',cmap)}
widths=font['/Widths']; first=int(font['/FirstChar'])
def width(s): return sum(float(widths[mapping[c]-first]) for c in s)*9/1000
def enc(s): return ByteStringObject(bytes(mapping[c] for c in s))
def nums(*values): return [FloatObject(v) for v in values]
separator='  |  '; domain='bhushaninfo.netlify.app'
link_start=start+width(separator); link_end=link_start+width(domain)
assert link_end<569.4
extra=[
    ([],b'q'),(nums(contact_gray,contact_gray,contact_gray),b'rg'),([],b'BT'),
    (nums(start,baseline),b'Td'),([NameObject('/F2'),NumberObject(9)],b'Tf'),([enc(separator)],b'Tj'),([],b'ET'),
    (nums(.12156863,.30588235,blue),b'rg'),([],b'BT'),
    (nums(link_start,baseline),b'Td'),([NameObject('/F2'),NumberObject(9)],b'Tf'),([enc(domain)],b'Tj'),([],b'ET'),
    (nums(.12156863,.30588235,blue),b'RG'),(nums(.5),b'w'),
    (nums(link_start,baseline-1),b'm'),(nums(link_end,baseline-1),b'l'),([],b'S'),([],b'Q')]
stream=ContentStream(page.get_contents(),writer)
ops=[]; inserted=False
for operands,operator in stream.operations:
    if operator==b'BDC' and len(operands)>1 and isinstance(operands[1],dict) and operands[1].get('/MCID')==6:
        ops.extend(extra); inserted=True
    ops.append((operands,operator))
assert inserted
stream.operations=ops; page.replace_contents(stream)
url='https://bhushaninfo.netlify.app/'
writer.add_annotation(0,Link(rect=(link_start,baseline-2,link_end,baseline+9),url=url))
with open(out,'wb') as f: writer.write(f)
result=PdfReader(out)
old=PdfReader(source).pages[0].extract_text()
new=result.pages[0].extract_text()
norm=lambda s:re.sub(r'\s+','',s)
assert norm(new.replace(separator+domain,''))==norm(old)
original=PdfReader(source)
assert len(result.pages)==len(original.pages)
assert len(result.pages[0]['/Annots'])==len(original.pages[0]['/Annots'])+1
for i in range(1,len(original.pages)):
    assert result.pages[i].extract_text()==original.pages[i].extract_text()
assert result.pages[0]['/Annots'][-1].get_object()['/A']['/URI']==url
print('Verified: added portfolio in existing contact row, original embedded font and 9-point size; all prior content unchanged.')
print('New link bounds:',link_start,link_end)
