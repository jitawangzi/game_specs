import re
import os

xml_path = r'.claude\specs\features\DeepSpaceTreasure\temp_unzipped\word\document.xml'
output_path = r'.claude\specs\features\DeepSpaceTreasure\content_v2.txt'

if os.path.exists(xml_path):
    with open(xml_path, 'r', encoding='utf-8') as f:
        content = f.read()
    
    # Simple regex to extract text content
    text_content = re.findall(r'<w:t[^>]*>(.*?)</w:t>', content)
    
    with open(output_path, 'w', encoding='utf-8') as f:
        f.write('\n'.join(text_content))
    print(f"Extracted {len(text_content)} lines to {output_path}")
else:
    print(f"File not found: {xml_path}")
