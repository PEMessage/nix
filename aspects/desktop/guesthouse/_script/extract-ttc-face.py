#!/usr/bin/env python3
"""Extract one face from an OpenType Collection (.ttc/.otc) into a standalone font."""
import sys

from fontTools.ttLib import TTCollection

collection_path, face_index, output_path = sys.argv[1], int(sys.argv[2]), sys.argv[3]
font = TTCollection(collection_path).fonts[face_index]
font.save(output_path)
