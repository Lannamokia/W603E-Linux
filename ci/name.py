#!/usr/bin/env python3
"""Map arbitrary tag names to a flat, portable asset name without changing the tag."""
import hashlib
import os
import re


def stem(tag, commit):
    if not tag:
        if not re.fullmatch('[0-9a-f]{40}', commit):
            raise ValueError('expected a commit SHA')
        return 'W603E-V2-' + commit[:12]
    encoded = ''.join(chr(c) if chr(c) in 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._+-'
                      else f'_{c:02X}' for c in tag.encode('utf-8'))
    if len(encoded) > 180:
        encoded = encoded[:155] + '-' + hashlib.sha256(tag.encode()).hexdigest()[:20]
    return 'W603E-V2-' + encoded


if __name__ == '__main__':
    print(stem(os.environ.get('TAG', ''), os.environ['COMMIT']))
