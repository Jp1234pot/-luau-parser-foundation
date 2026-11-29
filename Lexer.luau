--!strict

export type Position = {
	line: number,
	column: number,
	offset: number,
}

export type Span = {
	start: Position,
	["end"]: Position,
}

export type StringDelimiter =
	"SingleQuote"
	| "DoubleQuote"
	| "LongBracket"
	| "Backtick"

export type TriviaKind =
	"Whitespace"
	| "SingleLineComment"
	| "MultiLineComment"

export type TokenKind =
	"Eof"
	| "Identifier"
	| "Number"
	| "String"
	| "InterpStart"
	| "InterpMid"
	| "InterpEnd"
	| "Keyword"
	| "Symbol"
	| "Invalid"

export type Trivia = {
	kind: TriviaKind,
	lexeme: string,
	span: Span,
}

export type Token = {
	kind: TokenKind,
	lexeme: string,
	value: any,
	delimiter: StringDelimiter?,
	span: Span,
	leadingTrivia: { Trivia }?,
}

export type LexerModule = {
	tokenize: (source: string) -> { Token },
}

type Cursor = {
	line: number,
	column: number,
	offset: number,
}

local RESERVED_KEYWORDS: { [string]: boolean } = {
	local = true,
	do = true,
	while = true,
	repeat = true,
	until = true,
	end = true,
	else = true,
	elseif = true,
	return = true,
	break = true,
	if = true,
	for = true,
	function = true,
	["and"] = true,
	["or"] = true,
	["not"] = true,
	nil = true,
	["true"] = true,
	["false"] = true,
	["in"] = true,
	then = true,
}

local THREE_CHAR_SYMBOLS: { [string]: boolean } = {
	["..."] = true,
	["//="] = true,
	["..="] = true,
}

local TWO_CHAR_SYMBOLS: { [string]: boolean } = {
	["+="] = true,
	["-="] = true,
	["*="] = true,
	["/="] = true,
	["%="] = true,
	["^="] = true,
	["=="] = true,
	["~="] = true,
	[">="] = true,
	["<="] = true,
	[".."] = true,
	["//"] = true,
	["->"] = true,
	["::"] = true,
}
local ONE_CHAR_SYMBOLS: { [string]: boolean } = {
	["+"] = true,
	["-"] = true,
	["*"] = true,
	["/"] = true,
	["%"] = true,
	["^"] = true,
	["<"] = true,
	[">"] = true,
	["="] = true,
	["#"] = true,
	["."] = true,
	[","] = true,
	[";"] = true,
	[":"] = true,
	["("] = true,
	[")"] = true,
	["["] = true,
	["]"] = true,
	["{"] = true,
	["}"] = true,
	["?"] = true,
	["&"] = true,
	["|"] = true,
	["~"] = true,
}

local function clonePos(pos: Cursor): Position
	return {
		line = pos.line,
		column = pos.column,
		offset = pos.offset,
	}
end

local function makeSpan(startPos: Cursor, endPos: Cursor): Span
	return {
		start = clonePos(startPos),
		["end"] = clonePos(endPos),
	}
end

local function isAsciiDigit(byte: number): boolean
	return byte >= 48 and byte <= 57
end

local function isBinaryDigit(byte: number): boolean
	return byte == 48 or byte == 49
end

local function isHexDigit(byte: number): boolean
	return (byte >= 48 and byte <= 57)
		or (byte >= 65 and byte <= 70)
		or (byte >= 97 and byte <= 102)
end

local function isAsciiIdentStart(byte: number): boolean
	return (byte >= 65 and byte <= 90)
		or (byte >= 97 and byte <= 122)
		or byte == 95
end

local function isAsciiIdentPart(byte: number): boolean
	return isAsciiIdentStart(byte) or isAsciiDigit(byte)
end

local function isHorizontalSpace(byte: number): boolean
	return byte == 32 or byte == 9 or byte == 11 or byte == 12
end

local function isFiniteNumber(n: number?): boolean
	if type(n) ~= "number" then
		return false
	end
	if n ~= n then
		return false
	end
	if n == math.huge or n == -math.huge then
		return false
	end
	return true
end

local function decodeUtf8Codepoint(source: string, offset: number, len: number): (number?, number)
	local b0 = string.byte(source, offset)
	if b0 == nil then
		return nil, 0
	end
	if b0 < 128 then
		return b0, 1
	end
	if b0 >= 194 and b0 <= 223 then
		if offset + 1 > len then
			return nil, 0
		end
		local b1 = string.byte(source, offset + 1)
		if b1 == nil or b1 < 128 or b1 > 191 then
			return nil, 0
		end
		local cp = (b0 - 192) * 64 + (b1 - 128)
		return cp, 2
	end
	if b0 >= 224 and b0 <= 239 then
		if offset + 2 > len then
			return nil, 0
		end
		local b1 = string.byte(source, offset + 1)
		local b2 = string.byte(source, offset + 2)
		if b1 == nil or b2 == nil then
			return nil, 0
		end
		if b1 < 128 or b1 > 191 or b2 < 128 or b2 > 191 then
			return nil, 0
		end
		if b0 == 224 and b1 < 160 then
			return nil, 0
		end
		if b0 == 237 and b1 > 159 then
			return nil, 0
		end
		local cp = (b0 - 224) * 4096 + (b1 - 128) * 64 + (b2 - 128)
		return cp, 3
	end
	if b0 >= 240 and b0 <= 244 then
		if offset + 3 > len then
			return nil, 0
		end
		local b1 = string.byte(source, offset + 1)
		local b2 = string.byte(source, offset + 2)
		local b3 = string.byte(source, offset + 3)
		if b1 == nil or b2 == nil or b3 == nil then
			return nil, 0
		end
		if b1 < 128 or b1 > 191 or b2 < 128 or b2 > 191 or b3 < 128 or b3 > 191 then
			return nil, 0
		end
		if b0 == 240 and b1 < 144 then
			return nil, 0
		end
		if b0 == 244 and b1 > 143 then
			return nil, 0
		end
		local cp = (b0 - 240) * 262144
			+ (b1 - 128) * 4096
			+ (b2 - 128) * 64
			+ (b3 - 128)
		return cp, 4
	end
	return nil, 0
end

local function stepOneChar(source: string, pos: Cursor, len: number): (Cursor, Cursor)
	local b0 = string.byte(source, pos.offset)
	if b0 == nil then
		return clonePos(pos), clonePos(pos)
	end
	if b0 == 13 then
		if pos.offset + 1 <= len and string.byte(source, pos.offset + 1) == 10 then
			local endPos: Cursor = {
				line = pos.line + 1,
				column = 1,
				offset = pos.offset + 1,
			}
			local nextPos: Cursor = {
				line = pos.line + 1,
				column = 1,
				offset = pos.offset + 2,
			}
			return endPos, nextPos
		end
		local endPos: Cursor = {
			line = pos.line + 1,
			column = 1,
			offset = pos.offset,
		}
		local nextPos: Cursor = {
			line = pos.line + 1,
			column = 1,
			offset = pos.offset + 1,
		}
		return endPos, nextPos
	end
	if b0 == 10 then
		local endPos: Cursor = {
			line = pos.line + 1,
			column = 1,
			offset = pos.offset,
		}
		local nextPos: Cursor = {
			line = pos.line + 1,
			column = 1,
			offset = pos.offset + 1,
		}
		return endPos, nextPos
	end
	local cp, width = decodeUtf8Codepoint(source, pos.offset, len)
	if cp ~= nil and width > 0 then
		local endPos: Cursor = {
			line = pos.line,
			column = pos.column,
			offset = pos.offset + width - 1,
		}
		local nextPos: Cursor = {
			line = pos.line,
			column = pos.column + 1,
			offset = pos.offset + width,
		}
		return endPos, nextPos
	end
	local endPos: Cursor = {
		line = pos.line,
		column = pos.column,
		offset = pos.offset,
	}
	local nextPos: Cursor = {
		line = pos.line,
		column = pos.column + 1,
		offset = pos.offset + 1,
	}
	return endPos, nextPos
end

local function matchOpeningLongBracket(source: string, startOffset: number, len: number): (number?, number?)
	if string.byte(source, startOffset) ~= 91 then
		return nil, nil
	end
	local idx = startOffset + 1
	local eqCount = 0
	while idx <= len and string.byte(source, idx) == 61 do
		eqCount += 1
		idx += 1
	end
	if idx <= len and string.byte(source, idx) == 91 then
		return eqCount, idx + 1
	end
	return nil, nil
end

local function findClosingLongBracket(source: string, searchOffset: number, len: number, eqCount: number): (number?, number?)
	local idx = searchOffset
	while idx <= len do
		if string.byte(source, idx) == 93 then
			local j = idx + 1
			local matchedEq = 0
			while j <= len and string.byte(source, j) == 61 do
				matchedEq += 1
				j += 1
			end
			if matchedEq == eqCount and j <= len and string.byte(source, j) == 93 then
				return idx, j + 1
			end
		end
		idx += 1
	end
	return nil, nil
end

local function advanceCursorThroughRange(source: string, pos: Cursor, targetExclusiveOffset: number, len: number): (Cursor, Cursor)
	local cur = clonePos(pos)
	local lastEnd = clonePos(pos)
	while cur.offset < targetExclusiveOffset and cur.offset <= len do
		local endPos, nextPos = stepOneChar(source, cur, len)
		lastEnd = endPos
		cur = nextPos
	end
	return lastEnd, cur
end

local function makeToken(
	kind: TokenKind,
	lexeme: string,
	value: any,
	delimiter: StringDelimiter?,
	startPos: Cursor,
	endPos: Cursor,
	triviaList: { Trivia }
): Token
	local leading: { Trivia }? = nil
	if #triviaList > 0 then
		leading = triviaList
	end
	return {
		kind = kind,
		lexeme = lexeme,
		value = value,
		delimiter = delimiter,
		span = makeSpan(startPos, endPos),
		leadingTrivia = leading,
	}
end

local function consumeContiguousInvalidTail(
	source: string,
	startPos: Cursor,
	currentPos: Cursor,
	len: number
): (Cursor, Cursor)
	local lastEnd = clonePos(startPos)
	local cur = clonePos(currentPos)
	while cur.offset <= len do
		local b = string.byte(source, cur.offset)
		if b == nil then
			break
		end
		if isAsciiIdentPart(b) or b >= 128 then
			local endPos, nextPos = stepOneChar(
				source,
				cur,
				len
			)
			lastEnd = endPos
			cur = nextPos
		else
			break
		end
	end
	if cur.offset == startPos.offset then
		return stepOneChar(source, startPos, len)
	end
	return lastEnd, cur
end

local function parseBinaryValue(rawBody: string): number?
	local total = 0
	for i = 1, #rawBody do
		local ch = string.byte(rawBody, i)
		if ch == 48 then
			total = total * 2
		elseif ch == 49 then
			total = total * 2 + 1
		elseif ch == 95 then
			-- separator already validated
		else
			return nil
		end
	end
	return total
end

local function scanNumericOrInvalid(
	source: string,
	startPos: Cursor,
	len: number
): (TokenKind, string, any, Cursor, Cursor)
	local startOffset = startPos.offset
	local b0 = string.byte(source, startOffset) or 0

	if b0 == 48 and startOffset + 1 <= len then
		local b1 = string.byte(source, startOffset + 1) or 0
		if b1 == 120 or b1 == 88 then
			local idx = startOffset + 2
			local hasDigit = false
			local prevWasDigit = false
			local prevWasUnderscore = false
			local separatorValid = true
			local sawInvalidChar = false
			local hexDigitsBuf: { string } = {}

			while idx <= len do
				local ch = string.byte(source, idx) or 0
				if isHexDigit(ch) then
					hasDigit = true
					prevWasDigit = true
					prevWasUnderscore = false
					table.insert(
						hexDigitsBuf,
						string.char(ch)
					)
					idx += 1
				elseif ch == 95 then
					if not prevWasDigit or prevWasUnderscore then
						separatorValid = false
					end
					prevWasDigit = false
					prevWasUnderscore = true
					idx += 1
				elseif
					ch == 46
					or ch == 112
					or ch == 80
					or isAsciiIdentPart(ch)
					or ch >= 128
				then
					sawInvalidChar = true
					break
				else
					break
				end
			end

			if prevWasUnderscore then
				separatorValid = false
			end

			if sawInvalidChar or not hasDigit or not separatorValid then
				local scanIdx = idx
				while scanIdx <= len do
					local ch = string.byte(source, scanIdx) or 0
					if
						isAsciiIdentPart(ch)
						or ch >= 128
						or ch == 46
						or ch == 43
						or ch == 45
					then
						if ch == 43 or ch == 45 then
							local prevCh = string.byte(
								source,
								scanIdx - 1
							) or 0
							if
								prevCh ~= 112
								and prevCh ~= 80
								and prevCh ~= 101
								and prevCh ~= 69
							then
								break
							end
						end
						scanIdx += 1
					else
						break
					end
				end
				if scanIdx == startOffset + 2 then
					scanIdx = idx
				end
				local lexeme = string.sub(
					source,
					startOffset,
					scanIdx - 1
				)
				local endPos, nextPos =
					advanceCursorThroughRange(
						source,
						startPos,
						scanIdx,
						len
					)
				return "Invalid", lexeme, nil, endPos, nextPos
			end

			local strippedHex = table.concat(hexDigitsBuf)
			local converted = tonumber(strippedHex, 16)
			local lexeme = string.sub(
				source,
				startOffset,
				idx - 1
			)
			local endPos, nextPos = advanceCursorThroughRange(
				source,
				startPos,
				idx,
				len
			)
			if not isFiniteNumber(converted) then
				return "Invalid", lexeme, nil, endPos, nextPos
			end
			return "Number", lexeme, converted, endPos, nextPos
		end

		if b1 == 98 or b1 == 66 then
			local idx = startOffset + 2
			local hasDigit = false
			local prevWasDigit = false
			local prevWasUnderscore = false
			local separatorValid = true
			local sawInvalidChar = false
			local binDigitsBuf: { string } = {}

			while idx <= len do
				local ch = string.byte(source, idx) or 0
				if isBinaryDigit(ch) then
					hasDigit = true
					prevWasDigit = true
					prevWasUnderscore = false
					table.insert(
						binDigitsBuf,
						string.char(ch)
					)
					idx += 1
				elseif ch == 95 then
					if not prevWasDigit or prevWasUnderscore then
						separatorValid = false
					end
					prevWasDigit = false
					prevWasUnderscore = true
					idx += 1
				elseif
					isAsciiIdentPart(ch)
					or ch >= 128
					or ch == 46
				then
					sawInvalidChar = true
					break
				else
					break
				end
			end

			if prevWasUnderscore then
				separatorValid = false
			end

			if sawInvalidChar or not hasDigit or not separatorValid then
				local scanIdx = idx
				while scanIdx <= len do
					local ch = string.byte(source, scanIdx) or 0
					if
						isAsciiIdentPart(ch)
						or ch >= 128
						or ch == 46
					then
						scanIdx += 1
					else
						break
					end
				end
				if scanIdx == startOffset + 2 then
					scanIdx = idx
				end
				local lexeme = string.sub(
					source,
					startOffset,
					scanIdx - 1
				)
				local endPos, nextPos =
					advanceCursorThroughRange(
						source,
						startPos,
						scanIdx,
						len
					)
				return "Invalid", lexeme, nil, endPos, nextPos
			end

			local binStr = table.concat(binDigitsBuf)
			local val = parseBinaryValue(binStr)
			local lexeme = string.sub(
				source,
				startOffset,
				idx - 1
			)
			local endPos, nextPos = advanceCursorThroughRange(
				source,
				startPos,
				idx,
				len
			)
			if not isFiniteNumber(val) then
				return "Invalid", lexeme, nil, endPos, nextPos
			end
			return "Number", lexeme, val, endPos, nextPos
		end
	end

	local idx = startOffset
	local sawDot = false
	local prevWasDigit = false
	local prevWasUnderscore = false
	local separatorValid = true

	if b0 == 46 then
		sawDot = true
		idx += 1
		if
			idx <= len
			and isAsciiDigit(string.byte(source, idx) or 0)
		then
			prevWasDigit = true
			idx += 1
		else
			local endPos, nextPos = stepOneChar(
				source,
				startPos,
				len
			)
			return "Invalid", ".", nil, endPos, nextPos
		end
	end

	while idx <= len do
		local ch = string.byte(source, idx) or 0
		if isAsciiDigit(ch) then
			prevWasDigit = true
			prevWasUnderscore = false
			idx += 1
		elseif ch == 95 then
			if not prevWasDigit or prevWasUnderscore then
				separatorValid = false
			end
			prevWasDigit = false
			prevWasUnderscore = true
			idx += 1
		elseif ch == 46 then
			if prevWasUnderscore then
				separatorValid = false
			end
			if sawDot then
				break
			end
			if
				idx + 1 <= len
				and string.byte(source, idx + 1) == 46
			then
				break
			end
			if idx + 1 <= len then
				local nextB = string.byte(source, idx + 1) or 0
				if isAsciiIdentStart(nextB) or nextB >= 128 then
					break
				end
				if isAsciiDigit(nextB) then
					sawDot = true
					prevWasDigit = false
					prevWasUnderscore = false
					idx += 1
					continue
				end
			end
			sawDot = true
			prevWasDigit = false
			prevWasUnderscore = false
			idx += 1
			break
		else
			break
		end
	end

	if prevWasUnderscore then
		separatorValid = false
	end

	if idx <= len then
		local expCh = string.byte(source, idx) or 0
		if expCh == 101 or expCh == 69 then
			if prevWasUnderscore then
				separatorValid = false
			end
			idx += 1
			if idx <= len then
				local signCh = string.byte(source, idx) or 0
				if signCh == 43 or signCh == 45 then
					idx += 1
				end
			end
			local expDigits = 0
			local expPrevDigit = false
			local expPrevUnderscore = false
			while idx <= len do
				local dCh = string.byte(source, idx) or 0
				if isAsciiDigit(dCh) then
					expDigits += 1
					expPrevDigit = true
					expPrevUnderscore = false
					idx += 1
				elseif dCh == 95 then
					if not expPrevDigit or expPrevUnderscore then
						separatorValid = false
					end
					expPrevDigit = false
					expPrevUnderscore = true
					idx += 1
				else
					break
				end
			end
			if expPrevUnderscore then
				separatorValid = false
			end
			if expDigits == 0 or not separatorValid then
				local scanIdx = idx
				while scanIdx <= len do
					local tailCh = string.byte(
						source,
						scanIdx
					) or 0
					if
						isAsciiIdentPart(tailCh)
						or tailCh >= 128
					then
						scanIdx += 1
					else
						break
					end
				end
				local lexeme = string.sub(
					source,
					startOffset,
					scanIdx - 1
				)
				local endPos, nextPos =
					advanceCursorThroughRange(
						source,
						startPos,
						scanIdx,
						len
					)
				return "Invalid", lexeme, nil, endPos, nextPos
			end
		end
	end

	if idx <= len then
		local afterCh = string.byte(source, idx) or 0
		if isAsciiIdentStart(afterCh) or afterCh >= 128 then
			local scanIdx = idx
			while scanIdx <= len do
				local tailCh = string.byte(source, scanIdx) or 0
				if
					isAsciiIdentPart(tailCh)
					or tailCh >= 128
				then
					scanIdx += 1
				else
					break
				end
			end
			local lexeme = string.sub(
				source,
				startOffset,
				scanIdx - 1
			)
			local endPos, nextPos = advanceCursorThroughRange(
				source,
				startPos,
				scanIdx,
				len
			)
			return "Invalid", lexeme, nil, endPos, nextPos
		end
	end

	local rawSlice = string.sub(source, startOffset, idx - 1)
	if not separatorValid then
		local endPos, nextPos = advanceCursorThroughRange(
			source,
			startPos,
			idx,
			len
		)
		return "Invalid", rawSlice, nil, endPos, nextPos
	end

	local cleaned = string.gsub(rawSlice, "_", "")
	local converted = tonumber(cleaned)
	local endPos, nextPos = advanceCursorThroughRange(
		source,
		startPos,
		idx,
		len
	)
	if not isFiniteNumber(converted) then
		return "Invalid", rawSlice, nil, endPos, nextPos
	end

	return "Number", rawSlice, converted, endPos, nextPos
end

local function isHexTwoDigit(
	source: string,
	idx: number,
	len: number
): boolean
	if idx + 1 > len then
		return false
	end
	local b1 = string.byte(source, idx) or 0
	local b2 = string.byte(source, idx + 1) or 0
	return isHexDigit(b1) and isHexDigit(b2)
end

local function scanQuotedString(
	source: string,
	startPos: Cursor,
	len: number,
	quoteByte: number
): (TokenKind, string, string?, StringDelimiter?, Cursor, Cursor)
	local delimiter: StringDelimiter = if quoteByte == 39
		then "SingleQuote"
		else "DoubleQuote"
	local out: { string } = {}
	local idx = startPos.offset + 1
	local closed = false

	while idx <= len do
		local b = string.byte(source, idx) or 0
		if b == quoteByte then
			closed = true
			idx += 1
			break
		end
		if b == 10 or b == 13 then
			break
		end
		if b == 92 then
			idx += 1
			if idx > len then
				break
			end
			local esc = string.byte(source, idx) or 0
			if esc == 97 then
				table.insert(out, string.char(7))
				idx += 1
			elseif esc == 98 then
				table.insert(out, string.char(8))
				idx += 1
			elseif esc == 102 then
				table.insert(out, string.char(12))
				idx += 1
			elseif esc == 110 then
				table.insert(out, string.char(10))
				idx += 1
			elseif esc == 114 then
				table.insert(out, string.char(13))
				idx += 1
			elseif esc == 116 then
				table.insert(out, string.char(9))
				idx += 1
			elseif esc == 118 then
				table.insert(out, string.char(11))
				idx += 1
			elseif esc == 92 then
				table.insert(out, string.char(92))
				idx += 1
			elseif esc == 39 then
				table.insert(out, string.char(39))
				idx += 1
			elseif esc == 34 then
				table.insert(out, string.char(34))
				idx += 1
			elseif esc == 122 then
				idx += 1
				while idx <= len do
					local ws = string.byte(source, idx) or 0
					if
						isHorizontalSpace(ws)
						or ws == 10
						or ws == 13
					then
						idx += 1
					else
						break
					end
				end
			elseif esc == 10 then
				table.insert(out, string.char(10))
				idx += 1
			elseif esc == 13 then
				table.insert(out, string.char(10))
				idx += 1
				if
					idx <= len
					and string.byte(source, idx) == 10
				then
					idx += 1
				end
			elseif esc == 120 then
				if not isHexTwoDigit(source, idx + 1, len) then
					closed = false
					break
				end
				local hexPart = string.sub(
					source,
					idx + 1,
					idx + 2
				)
				local numVal = tonumber(hexPart, 16)
				if numVal == nil then
					closed = false
					break
				end
				table.insert(out, string.char(numVal))
				idx += 3
			elseif esc == 117 then
				if
					idx + 1 > len
					or string.byte(source, idx + 1) ~= 123
				then
					closed = false
					break
				end
				local closeBraceIdx = idx + 2
				while
					closeBraceIdx <= len
					and string.byte(source, closeBraceIdx) ~= 125
				do
					local hc = string.byte(
						source,
						closeBraceIdx
					) or 0
					if not isHexDigit(hc) then
						closeBraceIdx = 0
						break
					end
					closeBraceIdx += 1
				end
				if
					closeBraceIdx == 0
					or closeBraceIdx > len
					or closeBraceIdx == idx + 2
				then
					closed = false
					break
				end
				local hexDigits = string.sub(
					source,
					idx + 2,
					closeBraceIdx - 1
				)
				local cpNum = tonumber(hexDigits, 16)
				if
					cpNum == nil
					or cpNum < 0
					or cpNum > 0x10FFFF
				then
					closed = false
					break
				end
				local okUtf8, utf8Str = pcall(utf8.char, cpNum)
				if not okUtf8 or type(utf8Str) ~= "string" then
					closed = false
					break
				end
				table.insert(out, utf8Str)
				idx = closeBraceIdx + 1
			elseif isAsciiDigit(esc) then
				local dEnd = idx
				local count = 1
				while
					count < 3
					and dEnd + 1 <= len
					and isAsciiDigit(
						string.byte(source, dEnd + 1) or 0
					)
				do
					dEnd += 1
					count += 1
				end
				local decVal = tonumber(
					string.sub(source, idx, dEnd),
					10
				)
				if decVal == nil or decVal > 255 then
					closed = false
					break
				end
				table.insert(out, string.char(decVal))
				idx = dEnd + 1
			else
				closed = false
				break
			end
		else
			table.insert(out, string.sub(source, idx, idx))
			idx += 1
		end
	end

	if not closed then
		while idx <= len do
			local b = string.byte(source, idx) or 0
			if b == quoteByte then
				idx += 1
				break
			end
			if b == 10 or b == 13 then
				break
			end
			idx += 1
		end
		local lexeme = string.sub(
			source,
			startPos.offset,
			idx - 1
		)
		local endPos, nextPos = advanceCursorThroughRange(
			source,
			startPos,
			idx,
			len
		)
		return "Invalid", lexeme, nil, nil, endPos, nextPos
	end

	local lexeme = string.sub(source, startPos.offset, idx - 1)
	local endPos, nextPos = advanceCursorThroughRange(
		source,
		startPos,
		idx,
		len
	)
	return "String",
		lexeme,
		table.concat(out),
		delimiter,
		endPos,
		nextPos
end

local function scanLongBracketString(
	source: string,
	startPos: Cursor,
	len: number,
	eqCount: number,
	contentStartOffset: number
): (TokenKind, string, string?, StringDelimiter?, Cursor, Cursor)
	local closeStart, closeEnd = findClosingLongBracket(
		source,
		contentStartOffset,
		len,
		eqCount
	)
	if closeStart == nil or closeEnd == nil then
		local lexeme = string.sub(
			source,
			startPos.offset,
			len
		)
		local endPos, nextPos = advanceCursorThroughRange(
			source,
			startPos,
			len + 1,
			len
		)
		return "Invalid", lexeme, nil, nil, endPos, nextPos
	end

	local valueStart = contentStartOffset
	if valueStart < closeStart then
		local firstB = string.byte(source, valueStart) or 0
		if firstB == 10 then
			valueStart += 1
		elseif firstB == 13 then
			if
				valueStart + 1 < closeStart
				and string.byte(source, valueStart + 1) == 10
			then
				valueStart += 2
			else
				valueStart += 1
			end
		end
	end

	local lexeme = string.sub(
		source,
		startPos.offset,
		closeEnd - 1
	)
	local decodedValue = if valueStart <= closeStart - 1
		then string.sub(source, valueStart, closeStart - 1)
		else ""
	local endPos, nextPos = advanceCursorThroughRange(
		source,
		startPos,
		closeEnd,
		len
	)
	return "String",
		lexeme,
		decodedValue,
		"LongBracket",
		endPos,
		nextPos
end

local function tokenize(source: string): { Token }
	local tokens: { Token } = {}
	local len = #source
	local cursor: Cursor = {
		line = 1,
		column = 1,
		offset = 1,
	}
	local pendingTrivia: { Trivia } = {}

	while cursor.offset <= len do
		local b = string.byte(source, cursor.offset) or 0

		if isHorizontalSpace(b) or b == 10 or b == 13 then
			local trStart = clonePos(cursor)
			local trLastEnd = clonePos(cursor)
			while cursor.offset <= len do
				local wb = string.byte(source, cursor.offset) or 0
				if
					isHorizontalSpace(wb)
					or wb == 10
					or wb == 13
				then
					local endPos, nextPos = stepOneChar(
						source,
						cursor,
						len
					)
					trLastEnd = endPos
					cursor = nextPos
				else
					break
				end
			end
			local trLexeme = string.sub(
				source,
				trStart.offset,
				trLastEnd.offset
			)
			table.insert(pendingTrivia, {
				kind = "Whitespace",
				lexeme = trLexeme,
				span = makeSpan(trStart, trLastEnd),
			})
			continue
		end

		if
			b == 45
			and cursor.offset + 1 <= len
			and string.byte(source, cursor.offset + 1) == 45
		then
			local commentStart = clonePos(cursor)
			local afterDashOffset = cursor.offset + 2
			local eqCount, longContentOffset =
				matchOpeningLongBracket(
					source,
					afterDashOffset,
					len
				)
			if eqCount ~= nil and longContentOffset ~= nil then
				local closeStart, closeEnd =
					findClosingLongBracket(
						source,
						longContentOffset,
						len,
						eqCount
					)
				if closeStart ~= nil and closeEnd ~= nil then
					local lexeme = string.sub(
						source,
						commentStart.offset,
						closeEnd - 1
					)
					local endPos, nextPos =
						advanceCursorThroughRange(
							source,
							commentStart,
							closeEnd,
							len
						)
					table.insert(pendingTrivia, {
						kind = "MultiLineComment",
						lexeme = lexeme,
						span = makeSpan(commentStart, endPos),
					})
					cursor = nextPos
					continue
				else
					local lexeme = string.sub(
						source,
						commentStart.offset,
						len
					)
					local endPos, nextPos =
						advanceCursorThroughRange(
							source,
							commentStart,
							len + 1,
							len
						)
					table.insert(
						tokens,
						makeToken(
							"Invalid",
							lexeme,
							nil,
							nil,
							commentStart,
							endPos,
							pendingTrivia
						)
					)
					pendingTrivia = {}
					cursor = nextPos
					continue
				end
			else
				local scanIdx = afterDashOffset
				while scanIdx <= len do
					local cb = string.byte(source, scanIdx) or 0
					if cb == 10 or cb == 13 then
						break
					end
					scanIdx += 1
				end
				local lexeme = string.sub(
					source,
					commentStart.offset,
					scanIdx - 1
				)
				local endPos, nextPos = advanceCursorThroughRange(
					source,
					commentStart,
					scanIdx,
					len
				)
				table.insert(pendingTrivia, {
					kind = "SingleLineComment",
					lexeme = lexeme,
					span = makeSpan(commentStart, endPos),
				})
				cursor = nextPos
				continue
			end
		end

		if b == 39 or b == 34 then
			local kind, lexeme, val, delim, endPos, nextPos =
				scanQuotedString(source, cursor, len, b)
			table.insert(
				tokens,
				makeToken(
					kind,
					lexeme,
					val,
					delim,
					cursor,
					endPos,
					pendingTrivia
				)
			)
			pendingTrivia = {}
			cursor = nextPos
			continue
		end

		if b == 91 then
			local eqCount, contentStartOffset =
				matchOpeningLongBracket(
					source,
					cursor.offset,
					len
				)
			if eqCount ~= nil and contentStartOffset ~= nil then
				local kind, lexeme, val, delim, endPos, nextPos =
					scanLongBracketString(
						source,
						cursor,
						len,
						eqCount,
						contentStartOffset
					)
				table.insert(
					tokens,
					makeToken(
						kind,
						lexeme,
						val,
						delim,
						cursor,
						endPos,
						pendingTrivia
					)
				)
				pendingTrivia = {}
				cursor = nextPos
				continue
			end
		end

		if
			isAsciiDigit(b)
			or (
				b == 46
				and cursor.offset + 1 <= len
				and isAsciiDigit(
					string.byte(source, cursor.offset + 1) or 0
				)
			)
		then
			local kind, lexeme, val, endPos, nextPos =
				scanNumericOrInvalid(source, cursor, len)
			table.insert(
				tokens,
				makeToken(
					kind,
					lexeme,
					val,
					nil,
					cursor,
					endPos,
					pendingTrivia
				)
			)
			pendingTrivia = {}
			cursor = nextPos
			continue
		end

		if isAsciiIdentStart(b) then
			local identStart = clonePos(cursor)
			local idx = cursor.offset + 1
			while
				idx <= len
				and isAsciiIdentPart(
					string.byte(source, idx) or 0
				)
			do
				idx += 1
			end
			local lexeme = string.sub(
				source,
				identStart.offset,
				idx - 1
			)
			local endPos, nextPos = advanceCursorThroughRange(
				source,
				identStart,
				idx,
				len
			)
			if RESERVED_KEYWORDS[lexeme] == true then
				local kwVal: any = nil
				if lexeme == "true" then
					kwVal = true
				elseif lexeme == "false" then
					kwVal = false
				end
				table.insert(
					tokens,
					makeToken(
						"Keyword",
						lexeme,
						kwVal,
						nil,
						identStart,
						endPos,
						pendingTrivia
					)
				)
			else
				table.insert(
					tokens,
					makeToken(
						"Identifier",
						lexeme,
						nil,
						nil,
						identStart,
						endPos,
						pendingTrivia
					)
				)
			end
			pendingTrivia = {}
			cursor = nextPos
			continue
		end

		if cursor.offset + 2 <= len then
			local s3 = string.sub(
				source,
				cursor.offset,
				cursor.offset + 2
			)
			if THREE_CHAR_SYMBOLS[s3] == true then
				local endPos, nextPos = advanceCursorThroughRange(
					source,
					cursor,
					cursor.offset + 3,
					len
				)
				table.insert(
					tokens,
					makeToken(
						"Symbol",
						s3,
						nil,
						nil,
						cursor,
						endPos,
						pendingTrivia
					)
				)
				pendingTrivia = {}
				cursor = nextPos
				continue
			end
		end

		if cursor.offset + 1 <= len then
			local s2 = string.sub(
				source,
				cursor.offset,
				cursor.offset + 1
			)
			if TWO_CHAR_SYMBOLS[s2] == true then
				local endPos, nextPos = advanceCursorThroughRange(
					source,
					cursor,
					cursor.offset + 2,
					len
				)
				table.insert(
					tokens,
					makeToken(
						"Symbol",
						s2,
						nil,
						nil,
						cursor,
						endPos,
						pendingTrivia
					)
				)
				pendingTrivia = {}
				cursor = nextPos
				continue
			end
		end

		local s1 = string.sub(source, cursor.offset, cursor.offset)
		if ONE_CHAR_SYMBOLS[s1] == true then
			local endPos, nextPos = advanceCursorThroughRange(
				source,
				cursor,
				cursor.offset + 1,
				len
			)
			table.insert(
				tokens,
				makeToken(
					"Symbol",
					s1,
					nil,
					nil,
					cursor,
					endPos,
					pendingTrivia
				)
			)
			pendingTrivia = {}
			cursor = nextPos
			continue
		end

		local endPos, nextPos = consumeContiguousInvalidTail(
			source,
			cursor,
			cursor,
			len
		)
		local lexeme = string.sub(
			source,
			cursor.offset,
			endPos.offset
		)
		table.insert(
			tokens,
			makeToken(
				"Invalid",
				lexeme,
				nil,
				nil,
				cursor,
				endPos,
				pendingTrivia
			)
		)
		pendingTrivia = {}
		cursor = nextPos
	end

	local eofPos: Cursor = clonePos(cursor)
	local eofLeading: { Trivia }? = nil
	if #pendingTrivia > 0 then
		eofLeading = pendingTrivia
	end
	table.insert(tokens, {
		kind = "Eof",
		lexeme = "",
		value = nil,
		delimiter = nil,
		span = makeSpan(eofPos, eofPos),
		leadingTrivia = eofLeading,
	})

	return tokens
end

local Lexer: LexerModule = {
	tokenize = tokenize,
}

return Lexer
