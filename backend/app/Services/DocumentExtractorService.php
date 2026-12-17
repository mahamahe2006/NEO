<?php

declare(strict_types=1);

namespace NeoAi\Services;

/**
 * Zero-dependency document text extractor for PDF, DOCX, and plain-text attachments.
 * Uses PHP's built-in zlib functions for compressed PDF streams and DOCX XML entries.
 */
final class DocumentExtractorService
{
    private const MAX_TOTAL_CHARS = 4800;
    private const MAX_DOC_CHARS = 4200;

    /**
     * Extracts text across uploaded attachments (`content_base64` or pre-extracted `text_excerpt`).
     *
     * @param mixed $rawAttachments
     * @return array{
     *   context_text: string,
     *   extracted_excerpts: array<int, array{name: string, excerpt: string}>,
     *   unreadable_documents: array<int, string>
     * }
     */
    public function buildAttachmentContext(mixed $rawAttachments): array
    {
        if (!is_array($rawAttachments) || $rawAttachments === []) {
            return [
                'context_text' => '',
                'extracted_excerpts' => [],
                'unreadable_documents' => [],
            ];
        }

        $sections = [];
        $excerpts = [];
        $unreadable = [];
        $totalLen = 0;

        foreach ($rawAttachments as $item) {
            if (!is_array($item)) {
                continue;
            }

            $name = isset($item['name']) && is_string($item['name'])
                ? trim($item['name'])
                : 'document';
            $kind = isset($item['kind']) && is_string($item['kind'])
                ? strtolower(trim($item['kind']))
                : 'document';
            $ext = isset($item['extension']) && is_string($item['extension'])
                ? strtolower(trim($item['extension']))
                : '';
            if ($ext === '' && str_contains($name, '.')) {
                $ext = strtolower((string) pathinfo($name, PATHINFO_EXTENSION));
            }

            $excerpt = isset($item['text_excerpt']) && is_string($item['text_excerpt'])
                ? trim($item['text_excerpt'])
                : '';

            if ($excerpt === '' && isset($item['content_base64']) && is_string($item['content_base64']) && $item['content_base64'] !== '') {
                $rawB64 = $item['content_base64'];
                if (str_contains($rawB64, ',')) {
                    $parts = explode(',', $rawB64, 2);
                    $rawB64 = $parts[1] ?? $rawB64;
                }
                $binary = base64_decode($rawB64, true);
                if (is_string($binary) && $binary !== '') {
                    $excerpt = $this->extractFromBytes($binary, $ext, $name);
                }
            }

            if ($excerpt !== '') {
                $clean = $this->truncateClean($excerpt, self::MAX_DOC_CHARS);
                if ($totalLen + strlen($clean) > self::MAX_TOTAL_CHARS) {
                    $remaining = max(400, self::MAX_TOTAL_CHARS - $totalLen);
                    $clean = $this->truncateClean($clean, $remaining);
                }
                $totalLen += strlen($clean);
                $sections[] = "Document Name: {$name}\nExtracted Content:\n{$clean}";
                $excerpts[] = [
                    'name' => $name,
                    'excerpt' => $clean,
                ];
            } elseif ($kind === 'document' || in_array($ext, ['pdf', 'doc', 'docx', 'txt', 'md', 'csv'], true)) {
                $unreadable[] = $name;
            }
        }

        return [
            'context_text' => implode("\n\n---\n\n", $sections),
            'extracted_excerpts' => $excerpts,
            'unreadable_documents' => $unreadable,
        ];
    }

    public function extractFromBytes(string $bytes, string $extension, string $fileName = ''): string
    {
        $ext = strtolower(trim($extension));
        if ($ext === '' && str_contains($fileName, '.')) {
            $ext = strtolower((string) pathinfo($fileName, PATHINFO_EXTENSION));
        }

        if ($ext === 'pdf' || str_starts_with(ltrim($bytes), '%PDF-')) {
            return $this->extractPdfText($bytes);
        }

        if ($ext === 'docx' || str_starts_with($bytes, "PK\x03\x04")) {
            return $this->extractDocxText($bytes);
        }

        if ($ext === 'doc') {
            return $this->extractLegacyDocText($bytes);
        }

        return $this->cleanText($bytes);
    }

    public function extractPdfText(string $bytes): string
    {
        if (!preg_match_all('/<<(.*?)>>\s*stream(?:\r\n|\n|\r)(.*?)(?:\r\n|\n|\r)?endstream/s', $bytes, $streamMatches, PREG_SET_ORDER)) {
            if (!preg_match_all('/stream(?:\r\n|\n|\r)(.*?)(?:\r\n|\n|\r)?endstream/s', $bytes, $fallbackMatches)) {
                return '';
            }
            $streams = array_map(static fn (string $raw): array => ['', $raw], $fallbackMatches[1]);
        } else {
            $streams = array_map(static fn (array $m): array => [$m[1], $m[2]], $streamMatches);
        }

        $decodedStreams = [];
        $cmap = [];

        foreach ($streams as [$dict, $rawStream]) {
            $data = $this->decompressPdfStream($rawStream, $dict);
            if ($data === '') {
                continue;
            }
            $decodedStreams[] = $data;
            if (str_contains($data, 'beginbfchar') || str_contains($data, 'beginbfrange')) {
                $this->parseToUnicodeCmap($data, $cmap);
            }
        }

        // Handle PDF 1.5+ object streams (/ObjStm) that may wrap content streams or ToUnicode data.
        foreach ($decodedStreams as $streamData) {
            if (preg_match_all('/<<[^>]*\/Type\s*\/ObjStm[^>]*>>\s*stream/s', $streamData)) {
                continue;
            }
            if (str_contains($streamData, 'beginbfchar') || str_contains($streamData, 'beginbfrange')) {
                $this->parseToUnicodeCmap($streamData, $cmap);
            }
        }

        $chunks = [];
        foreach ($decodedStreams as $data) {
            if (str_contains($data, 'beginbfchar') || str_contains($data, 'begincmap')) {
                continue;
            }
            $extracted = $this->extractTextFromContentStream($data, $cmap);
            if ($extracted !== '') {
                $chunks[] = $extracted;
            }
        }

        $joined = $this->cleanText(implode("\n", $chunks));
        if ($joined !== '') {
            return $joined;
        }

        // Fallback: uncompressed literal PDF strings or readable plain-text sequences outside BT/ET.
        $fallbackParts = [];
        foreach ($decodedStreams as $data) {
            if (preg_match_all('/\(([^()\\\\]*(?:\\\\.[^()\\\\]*)*)\)/s', $data, $litMatches)) {
                foreach ($litMatches[1] as $lit) {
                    $decoded = $this->unescapePdfLiteral($lit);
                    if (preg_match('/[A-Za-z0-9]/', $decoded) === 1 && strlen(trim($decoded)) >= 2) {
                        $fallbackParts[] = trim($decoded);
                    }
                }
            }
        }

        return $this->cleanText(implode(' ', $fallbackParts));
    }

    /**
     * @param array<string, string> $cmap
     */
    private function extractTextFromContentStream(string $data, array $cmap): string
    {
        $blocks = [];
        if (preg_match_all('/\bBT\b(.*?)\bET\b/s', $data, $btMatches)) {
            $blocks = $btMatches[1];
        } elseif (preg_match('/\b(?:Tj|TJ)\b/', $data) === 1) {
            $blocks = [$data];
        } else {
            return '';
        }

        $lines = [];
        foreach ($blocks as $block) {
            // Tokenize arrays [...] TJ, single (...) Tj or <hex> Tj, and line movement operators.
            $pattern = '/\[((?:[^\[\]]|\((?:\\\\.|[^\\\\()])*\)|<[0-9A-Fa-f\s]*>)*)\]\s*TJ|\(([^\\\\()]*(?:\\\\.[^\\\\()]*)*)\)\s*(?:Tj|\'|")|<([0-9A-Fa-f\s]+)>\s*(?:Tj|\'|")|\b(T\*|Td|TD|Tm)\b/s';
            if (!preg_match_all($pattern, $block, $tokens, PREG_SET_ORDER)) {
                continue;
            }

            $buf = '';
            foreach ($tokens as $tok) {
                if (!empty($tok[1])) {
                    $buf .= $this->decodeTjArray($tok[1], $cmap);
                } elseif (isset($tok[2]) && $tok[2] !== '') {
                    $buf .= $this->unescapePdfLiteral($tok[2]);
                } elseif (!empty($tok[3])) {
                    $buf .= $this->decodePdfHexString($tok[3], $cmap);
                } elseif (!empty($tok[4])) {
                    $op = $tok[4];
                    if ($op === 'T*' || $op === 'TD' || $op === 'Td' || $op === 'Tm') {
                        if ($buf !== '' && !str_ends_with($buf, "\n") && !str_ends_with($buf, ' ')) {
                            $buf .= "\n";
                        }
                    }
                }
            }

            $trimmed = trim($buf);
            if ($trimmed !== '') {
                $lines[] = $trimmed;
            }
        }

        return implode("\n", $lines);
    }

    /**
     * @param array<string, string> $cmap
     */
    private function decodeTjArray(string $inside, array $cmap): string
    {
        if (!preg_match_all('/\(([^\\\\()]*(?:\\\\.[^\\\\()]*)*)\)|<([0-9A-Fa-f\s]+)>|(-?\d+(?:\.\d+)?)/s', $inside, $parts, PREG_SET_ORDER)) {
            return '';
        }

        $out = '';
        foreach ($parts as $part) {
            if (isset($part[1]) && $part[1] !== '') {
                $out .= $this->unescapePdfLiteral($part[1]);
            } elseif (!empty($part[2])) {
                $out .= $this->decodePdfHexString($part[2], $cmap);
            } elseif (!empty($part[3])) {
                $num = (float) $part[3];
                if ($num <= -120.0 && $out !== '' && !str_ends_with($out, ' ') && !str_ends_with($out, "\n")) {
                    $out .= ' ';
                }
            }
        }

        return $out;
    }

    /**
     * @param array<string, string> $cmap
     */
    private function parseToUnicodeCmap(string $data, array &$cmap): void
    {
        if (preg_match_all('/beginbfchar\s*(.*?)\s*endbfchar/s', $data, $charBlocks)) {
            foreach ($charBlocks[1] as $block) {
                if (preg_match_all('/<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>/', $block, $pairs, PREG_SET_ORDER)) {
                    foreach ($pairs as $pair) {
                        $src = strtoupper(trim($pair[1]));
                        $dst = $this->hexToUtf8($pair[2]);
                        if ($dst !== '') {
                            $cmap[$src] = $dst;
                        }
                    }
                }
            }
        }

        if (preg_match_all('/beginbfrange\s*(.*?)\s*endbfrange/s', $data, $rangeBlocks)) {
            foreach ($rangeBlocks[1] as $block) {
                // Array form: <start> <end> [<u1> <u2> ...]
                if (preg_match_all('/<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>\s*\[(.*?)\]/s', $block, $arrRanges, PREG_SET_ORDER)) {
                    foreach ($arrRanges as $r) {
                        $start = hexdec($r[1]);
                        $end = hexdec($r[2]);
                        $hexLen = strlen($r[1]);
                        if ($end - $start > 1024) {
                            continue;
                        }
                        preg_match_all('/<([0-9A-Fa-f]+)>/', $r[3], $targets);
                        $idx = 0;
                        for ($code = $start; $code <= $end && isset($targets[1][$idx]); $code++, $idx++) {
                            $src = strtoupper(str_pad(dechex((int) $code), $hexLen, '0', STR_PAD_LEFT));
                            $dst = $this->hexToUtf8($targets[1][$idx]);
                            if ($dst !== '') {
                                $cmap[$src] = $dst;
                            }
                        }
                    }
                }
                // Sequential form: <start> <end> <targetStart>
                if (preg_match_all('/<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>/', $block, $seqRanges, PREG_SET_ORDER)) {
                    foreach ($seqRanges as $r) {
                        $start = hexdec($r[1]);
                        $end = hexdec($r[2]);
                        $dstStart = hexdec($r[3]);
                        $hexLen = strlen($r[1]);
                        $dstLen = strlen($r[3]);
                        if ($end - $start > 1024) {
                            continue;
                        }
                        for ($offset = 0; ($start + $offset) <= $end; $offset++) {
                            $src = strtoupper(str_pad(dechex((int) ($start + $offset)), $hexLen, '0', STR_PAD_LEFT));
                            $dstHex = str_pad(dechex((int) ($dstStart + $offset)), $dstLen, '0', STR_PAD_LEFT);
                            $dst = $this->hexToUtf8($dstHex);
                            if ($dst !== '') {
                                $cmap[$src] = $dst;
                            }
                        }
                    }
                }
            }
        }
    }

    /**
     * @param array<string, string> $cmap
     */
    private function decodePdfHexString(string $hexRaw, array $cmap): string
    {
        $hex = strtoupper((string) preg_replace('/\s+/', '', $hexRaw));
        if ($hex === '') {
            return '';
        }
        if (strlen($hex) % 2 !== 0) {
            $hex .= '0';
        }

        if (str_starts_with($hex, 'FEFF')) {
            return $this->hexToUtf8(substr($hex, 4));
        }

        if ($cmap !== []) {
            $out = '';
            $matchedAny = false;
            $len = strlen($hex);
            // Try 4-hex CID glyphs first if divisible by 4 and present in map, otherwise 2-hex glyphs.
            $i = 0;
            while ($i < $len) {
                if ($i + 4 <= $len) {
                    $code4 = substr($hex, $i, 4);
                    if (isset($cmap[$code4])) {
                        $out .= $cmap[$code4];
                        $matchedAny = true;
                        $i += 4;
                        continue;
                    }
                }
                if ($i + 2 <= $len) {
                    $code2 = substr($hex, $i, 2);
                    if (isset($cmap[$code2])) {
                        $out .= $cmap[$code2];
                        $matchedAny = true;
                        $i += 2;
                        continue;
                    }
                }
                $i += 2;
            }
            if ($matchedAny) {
                return $out;
            }
        }

        $bin = @hex2bin($hex);
        if (!is_string($bin)) {
            return '';
        }
        // Check if UTF-16BE without BOM (alternating 0x00 bytes).
        if (strlen($bin) >= 4 && strlen($bin) % 2 === 0 && substr_count($bin, "\x00") >= (int) (strlen($bin) / 3)) {
            $utf = $this->utf16BeToUtf8($bin);
            if ($utf !== '') {
                return $utf;
            }
        }

        return $this->ensureUtf8($bin);
    }

    private function hexToUtf8(string $hex): string
    {
        $clean = preg_replace('/[^0-9A-Fa-f]/', '', $hex) ?? '';
        if ($clean === '') {
            return '';
        }
        if (strlen($clean) % 2 !== 0) {
            $clean = '0' . $clean;
        }
        $bin = @hex2bin($clean);
        if (!is_string($bin) || $bin === '') {
            return '';
        }
        if (strlen($bin) === 1) {
            $ord = ord($bin);
            return ($ord >= 0x20 && $ord <= 0x7E) || $ord === 0x0A || $ord === 0x09
                ? $bin
                : $this->ensureUtf8($bin);
        }
        return $this->utf16BeToUtf8($bin);
    }

    private function unescapePdfLiteral(string $raw): string
    {
        $raw = str_replace(["\\\r\n", "\\\n", "\\\r"], '', $raw);
        $raw = preg_replace_callback('/\\\\([0-7]{1,3})/', static function (array $m): string {
            $code = octdec($m[1]);
            return chr((int) ($code & 0xFF));
        }, $raw) ?? $raw;
        $raw = strtr($raw, [
            '\\n' => "\n",
            '\\r' => "\n",
            '\\t' => ' ',
            '\\b' => '',
            '\\f' => "\n",
            '\\(' => '(',
            '\\)' => ')',
            '\\\\' => '\\',
        ]);
        return $this->ensureUtf8($raw);
    }

    private function decompressPdfStream(string $raw, string $dict): string
    {
        $trimmed = trim($raw, "\r\n");
        $hasFlate = str_contains($dict, 'FlateDecode');
        if ($hasFlate || (strlen($trimmed) >= 2 && ord($trimmed[0]) === 0x78)) {
            $out = @gzuncompress($raw);
            if (is_string($out) && $out !== '') {
                return $out;
            }
            $out = @gzuncompress($trimmed);
            if (is_string($out) && $out !== '') {
                return $out;
            }
            $out = @gzinflate(substr($trimmed, 2));
            if (is_string($out) && $out !== '') {
                return $out;
            }
        }
        return $raw;
    }

    public function extractDocxText(string $bytes): string
    {
        // Locate End of Central Directory (PK\x05\x06) to read exact sizes even when local flags set size=0.
        $eocdPos = strrpos($bytes, "PK\x05\x06");
        $xml = '';
        if ($eocdPos !== false && $eocdPos + 22 <= strlen($bytes)) {
            $eocd = unpack('vdisk/vcdDisk/ventriesDisk/ventriesTotal/VcdSize/VcdOffset', substr($bytes, $eocdPos + 4, 16));
            $offset = (int) ($eocd['cdOffset'] ?? 0);
            $entries = (int) ($eocd['entriesTotal'] ?? 0);

            for ($i = 0; $i < $entries && $offset + 46 <= strlen($bytes); $i++) {
                if (substr($bytes, $offset, 4) !== "PK\x01\x02") {
                    break;
                }
                $hdr = unpack(
                    'vverMade/vverNeed/vflags/vmethod/vmtime/vmdate/Vcrc/VcompSize/VuncompSize/vnameLen/vextraLen/vcommentLen/vdisk/vintAttr/VextAttr/VlocalOffset',
                    substr($bytes, $offset + 4, 42)
                );
                $nameLen = (int) ($hdr['nameLen'] ?? 0);
                $extraLen = (int) ($hdr['extraLen'] ?? 0);
                $commentLen = (int) ($hdr['commentLen'] ?? 0);
                $fileName = substr($bytes, $offset + 46, $nameLen);
                $offset += 46 + $nameLen + $extraLen + $commentLen;

                if ($fileName === 'word/document.xml') {
                    $localOff = (int) ($hdr['localOffset'] ?? 0);
                    if (substr($bytes, $localOff, 4) === "PK\x03\x04" && $localOff + 30 <= strlen($bytes)) {
                        $lHdr = unpack('vnameLen/vextraLen', substr($bytes, $localOff + 26, 4));
                        $dataStart = $localOff + 30 + (int) $lHdr['nameLen'] + (int) $lHdr['extraLen'];
                        $compSize = (int) ($hdr['compSize'] ?? 0);
                        $compData = substr($bytes, $dataStart, $compSize);
                        $method = (int) ($hdr['method'] ?? 0);
                        if ($method === 0) {
                            $xml = $compData;
                        } elseif ($method === 8) {
                            $inflated = @gzinflate($compData);
                            if (is_string($inflated)) {
                                $xml = $inflated;
                            }
                        }
                    }
                    break;
                }
            }
        }

        if ($xml === '') {
            return '';
        }

        $xml = str_replace(['</w:p>', '</w:tr>', '<w:br/>', '<w:br />'], "\n", $xml);
        $xml = str_replace(['</w:tc>', '<w:tab/>', '<w:tab />'], ' ', $xml);
        $plain = strip_tags($xml);
        $plain = html_entity_decode($plain, ENT_QUOTES | ENT_XML1, 'UTF-8');
        return $this->cleanText($plain);
    }

    private function extractLegacyDocText(string $bytes): string
    {
        if (preg_match_all('/[\x20-\x7E]{6,}/', $bytes, $m)) {
            $filtered = array_filter($m[0], static function (string $s): bool {
                return preg_match('/[A-Za-z]{3,}/', $s) === 1
                    && !str_contains($s, 'Microsoft Word')
                    && !str_contains($s, 'Root Entry');
            });
            return $this->cleanText(implode(' ', $filtered));
        }
        return '';
    }

    private function cleanText(string $raw): string
    {
        $raw = $this->ensureUtf8($raw);
        $clean = preg_replace('/[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]+/u', ' ', $raw) ?? $raw;
        $clean = preg_replace('/[ \t]+/u', ' ', $clean) ?? $clean;
        $clean = preg_replace('/\n{3,}/u', "\n\n", $clean) ?? $clean;
        return trim($clean);
    }

    private function truncateClean(string $text, int $maxChars): string
    {
        $clean = $this->cleanText($text);
        if (strlen($clean) <= $maxChars) {
            return $clean;
        }
        $slice = substr($clean, 0, $maxChars);
        if (function_exists('iconv')) {
            $safe = @iconv('UTF-8', 'UTF-8//IGNORE', $slice);
            if (is_string($safe)) {
                $slice = $safe;
            }
        }
        return rtrim($slice) . '...';
    }

    private function ensureUtf8(string $raw): string
    {
        if ($raw === '' || preg_match('//u', $raw) === 1) {
            return $raw;
        }
        if (function_exists('iconv')) {
            $converted = @iconv('Windows-1252', 'UTF-8//IGNORE', $raw);
            if (is_string($converted) && $converted !== '') {
                return $converted;
            }
        }
        return preg_replace('/[^\x09\x0A\x0D\x20-\x7E]/', ' ', $raw) ?? '';
    }

    private function utf16BeToUtf8(string $bin): string
    {
        if (function_exists('iconv')) {
            $utf = @iconv('UTF-16BE', 'UTF-8//IGNORE', $bin);
            if (is_string($utf) && $utf !== '') {
                return $utf;
            }
        }
        $out = '';
        $len = strlen($bin);
        for ($i = 0; $i + 1 < $len; $i += 2) {
            $cp = (ord($bin[$i]) << 8) | ord($bin[$i + 1]);
            if ($cp < 0x80) {
                $out .= chr($cp);
            } elseif ($cp < 0x800) {
                $out .= chr(0xC0 | ($cp >> 6)) . chr(0x80 | ($cp & 0x3F));
            } else {
                $out .= chr(0xE0 | ($cp >> 12)) . chr(0x80 | (($cp >> 6) & 0x3F)) . chr(0x80 | ($cp & 0x3F));
            }
        }
        return $out;
    }
}
