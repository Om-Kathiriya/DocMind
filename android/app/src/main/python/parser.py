import json
import re
from pdfminer.high_level import extract_pages
from pdfminer.layout import LTTextContainer, LTTextLine

def parse_pdf_layout(pdf_path):
    extracted_elements = []
    
    try:
        pages = list(extract_pages(pdf_path))
    except Exception as e:
        return json.dumps({"status": "error", "message": f"Failed to parse PDF: {str(e)}"})
        
    # Regex to detect standard section headings (numbered with dot/comma/space/dash or fully capitalized)
    heading_regex = re.compile(
        r'^('
        r'\d+(\.\d+)*[\.\,\s\-]?\s+[A-Z\s\-]{3,}' # e.g. "1. INTRODUCTION", "1, INTRODUCTION", "4. TYPE-STYLE"
        r'|[A-Z\s\-]{4,}'                        # e.g. "ABSTRACT", "INTRODUCTION"
        r'|\d+(\.\d+)*[\.\,\s\-]?\s+[A-Za-z\s\-]+' # e.g. "5.1, Subheadings", "5.1.1. Sub-subheadings"
        r')$'
    )
    
    def get_all_lines(element):
        lines = []
        if isinstance(element, LTTextLine):
            lines.append(element)
        elif hasattr(element, "__iter__"):
            for child in element:
                lines.extend(get_all_lines(child))
        return lines

    def classify_line(line, page_width):
        x0, y0, x1, y1 = line.bbox
        mid_x = page_width / 2
        cx = (x0 + x1) / 2
        
        # If the line spans more than 60% of the page width
        if (x1 - x0) > page_width * 0.60:
            return "full"
            
        # Margin tolerance (e.g. 5% of page width)
        margin = page_width * 0.05
        
        if x1 <= mid_x + margin and cx < mid_x:
            return "left"
        elif x0 >= mid_x - margin and cx > mid_x:
            return "right"
        else:
            return "full"

    for page_num, page_layout in enumerate(pages):
        actual_page_num = page_num + 1
        page_width = page_layout.width
        page_height = page_layout.height
        
        # 1. Extract all lines from the page layout recursively
        all_lines = get_all_lines(page_layout)
        if not all_lines:
            continue
            
        # 2. Determine if this page is actually two-column
        left_count = sum(1 for l in all_lines if classify_line(l, page_width) == "left")
        right_count = sum(1 for l in all_lines if classify_line(l, page_width) == "right")
        is_two_column = (left_count >= 3) and (right_count >= 3)
        
        # 3. Classify all lines
        classified_lines = []
        for line in all_lines:
            cls = classify_line(line, page_width) if is_two_column else "full"
            classified_lines.append((line.bbox[1], cls, line)) # store y0 coordinate for top-to-bottom sorting
            
        # 4. Sort lines top-to-bottom (y0 descending)
        classified_lines.sort(key=lambda x: x[0], reverse=True)
        
        # 5. Order the lines correctly by columns
        ordered_lines = []
        current_column_seg = []
        
        for y0, cls, line in classified_lines:
            if cls == "full":
                if current_column_seg:
                    left_seg = [l for l in current_column_seg if l[1] == "left"]
                    right_seg = [l for l in current_column_seg if l[1] == "right"]
                    ordered_lines.extend([l[2] for l in left_seg])
                    ordered_lines.extend([l[2] for l in right_seg])
                    current_column_seg = []
                ordered_lines.append(line)
            else:
                current_column_seg.append((y0, cls, line))
                
        if current_column_seg:
            left_seg = [l for l in current_column_seg if l[1] == "left"]
            right_seg = [l for l in current_column_seg if l[1] == "right"]
            ordered_lines.extend([l[2] for l in left_seg])
            ordered_lines.extend([l[2] for l in right_seg])

        # 6. Group the ordered lines into paragraphs/headings/lists
        current_group_lines = []
        current_group_bbox = None
        current_group_cls = None
        group_lines_objs = []
        
        def flush_group(lines, bbox, group_cls):
            if not lines:
                return
            group_text = "\n".join(lines).strip()
            if not group_text:
                return
                
            # Compute average font size and bold status for this group
            font_sizes = []
            font_names = []
            for text_line in group_lines_objs:
                for character in text_line:
                    if hasattr(character, "size"):
                        font_sizes.append(character.size)
                    if hasattr(character, "fontname"):
                        font_names.append(character.fontname)
                            
            avg_font_size = sum(font_sizes) / len(font_sizes) if font_sizes else 10.0
            is_bold = any("bold" in name.lower() for name in font_names) if font_names else False
            
            elem_type = "paragraph"
            # Classify headings based on regex pattern
            if heading_regex.match(group_text) and len(group_text) < 120:
                elem_type = "heading"
            # Classify headings based on font size/weight
            elif (avg_font_size > 11.5 and is_bold and len(group_text) < 120) or (avg_font_size > 13.0 and len(group_text) < 150):
                elem_type = "heading"
            # Classify list items
            elif group_text.startswith(("-", "*", "•")) or (len(group_text) > 2 and group_text[0].isdigit() and group_text[1] == '.'):
                elem_type = "list"
                
            gx0, gy0, gx1, gy1 = bbox
            flipped_gy0 = page_height - gy1
            flipped_gy1 = page_height - gy0
            
            extracted_elements.append({
                "type": elem_type,
                "page": actual_page_num,
                "bbox": [gx0, flipped_gy0, gx1, flipped_gy1],
                "text": group_text
            })

        for line in ordered_lines:
            line_text = line.get_text().strip()
            if not line_text:
                continue
                
            line_cls = classify_line(line, page_width) if is_two_column else "full"
            
            # Check if this line is a heading or list item
            is_line_heading = heading_regex.match(line_text) and len(line_text) < 120
            is_line_list = line_text.startswith(("-", "*", "•")) or (len(line_text) > 2 and line_text[0].isdigit() and line_text[1] == '.')
            
            should_start_new_group = False
            if is_line_heading or is_line_list:
                should_start_new_group = True
            elif current_group_cls is not None and line_cls != current_group_cls:
                should_start_new_group = True
            elif current_group_bbox is not None:
                gap = current_group_bbox[1] - line.bbox[3]
                line_height = line.bbox[3] - line.bbox[1]
                if gap > max(15.0, line_height * 1.8):
                    should_start_new_group = True
                    
            if should_start_new_group:
                if current_group_lines:
                    flush_group(current_group_lines, current_group_bbox, current_group_cls)
                    current_group_lines = []
                    group_lines_objs = []
                    current_group_bbox = None
                    current_group_cls = None
                
                if is_line_heading or is_line_list:
                    # Flush this line as its own group immediately
                    group_lines_objs = [line]
                    flush_group([line_text], line.bbox, line_cls)
                    group_lines_objs = []
                else:
                    # Start a new paragraph group with this line
                    current_group_lines.append(line_text)
                    group_lines_objs.append(line)
                    current_group_bbox = list(line.bbox)
                    current_group_cls = line_cls
            else:
                # Accumulate line to the current paragraph group
                current_group_lines.append(line_text)
                group_lines_objs.append(line)
                if current_group_bbox is None:
                    current_group_bbox = list(line.bbox)
                    current_group_cls = line_cls
                else:
                    current_group_bbox[0] = min(current_group_bbox[0], line.bbox[0])
                    current_group_bbox[1] = min(current_group_bbox[1], line.bbox[1])
                    current_group_bbox[2] = max(current_group_bbox[2], line.bbox[2])
                    current_group_bbox[3] = max(current_group_bbox[3], line.bbox[3])
                    
        if current_group_lines:
            flush_group(current_group_lines, current_group_bbox, current_group_cls)
            
    return json.dumps(extracted_elements)
