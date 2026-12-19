import re
from pypdf import PdfReader, PdfWriter
from pypdf.generic import ContentStream, ByteStringObject

source='tmp/pdfs/experience-source.pdf'
output='output/pdf/Bhushan_Patil_DotNet_PY_2_6_Years.pdf'
reader=PdfReader(source)
page=reader.pages[0]
font=page['/Resources']['/Font']['/F2'].get_object()
cmap=font['/ToUnicode'].get_object().get_data().decode()
mapping={chr(int(b,16)):int(a,16) for a,b in re.findall(r'<([0-9A-F]{2})>\s*<([0-9A-F]{4})>',cmap)}
widths=font['/Widths']; first=int(font['/FirstChar'])
def width(s): return sum(float(widths[mapping[c]-first]) for c in s)*9/1000
raw=page.extract_text()
summary=raw.split('PROFILE SUMMARY\n',1)[1].split('\nWHAT I BRING',1)[0]
summary=re.sub(r'\s+',' ',summary).strip()
updated=summary.replace('Full stack engineer who','Full stack engineer with 2.6 years of experience who',1)
assert updated!=summary
wrapped=[]; line=''
for word in updated.split():
    candidate=(line+' '+word).strip()
    if width(candidate)>526.8 and line:
        wrapped.append(line); line=word
    else: line=candidate
wrapped.append(line)
assert len(wrapped)==5,len(wrapped)
stream=ContentStream(page.get_contents(),reader)
new_ops=[]; y=None; current_font=None; replaced=0
for operands,operator in stream.operations:
    if operator==b'Td': y=float(operands[1])
    if operator==b'Tf': current_font=str(operands[0])
    if operator in (b'Tj',b'TJ') and current_font=='/F2' and y is not None and 642.5<=y<=684:
        s=wrapped[replaced]
        new_ops.append(([ByteStringObject(bytes(mapping[c] for c in s))],b'Tj'))
        replaced+=1
    else: new_ops.append((operands,operator))
assert replaced==5,replaced
stream.operations=new_ops
page.replace_contents(stream)
writer=PdfWriter(); writer.clone_document_from_reader(reader)
with open(output,'wb') as f: writer.write(f)
result=PdfReader(output)
norm=lambda t:re.sub(r'\s+',' ',t).strip()
assert norm(result.pages[0].extract_text())==norm(raw.replace('Full stack engineer who','Full stack engineer with 2.6 years of experience who',1))
assert len(result.pages)==len(reader.pages)
assert len(result.pages[0]['/Annots'])==len(page['/Annots'])
print('Updated only the five existing summary lines using the original embedded font, 9-point size, and unchanged baseline positions.')
print('\n'.join(wrapped))
