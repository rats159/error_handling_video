package demo

import "base:runtime"
import "core:fmt"
// Basic parser following the grammar on the right-hand side of https://www.json.org/json-en.html

import "core:os"

Json_Error_Type :: enum {
	Unexpected_End_Of_File,
	Expectation_Failed,
	Invalid_String_Character,
	Invalid_Escape,
	Invalid_Hex_Digit,
	Invalid_Keyword,
}

Json_Error :: struct {
	type:    Json_Error_Type,
	message: string,
	line:    int,
	column:  int,
	loc:     runtime.Source_Code_Location,
}

Parser :: struct {
	data:   ^[]byte,
	line:   int,
	column: int,
}

main :: proc() {
	data := os.read_entire_file("data.json") or_else panic("Failed to open file!")
	err := parse_json(data)
	if err != nil {
		err := err.?
		fmt.printfln(
			`JSON Error:
  Type: %s
  Message: %s
  At %d:%d
  From: %v`,
			err.type,
			err.message,
			err.line + 1,
			err.column + 1,
			err.loc,
		)
	}
}

@(require_results)
parse_json :: proc(data: []byte) -> Maybe(Json_Error) {
	data := data
	parser := Parser {
		data = &data,
	}
	return parse_element(&parser)
}

@(require_results)
parse_element :: proc(parser: ^Parser) -> Maybe(Json_Error) {
	skip_whitespace(parser) or_return
	parse_value(parser) or_return
	skip_whitespace(parser) or_return
	return {}
}

@(require_results)
parse_value :: proc(parser: ^Parser) -> Maybe(Json_Error) {
	switch peek(parser) or_return {
	case '{':
		parse_object(parser) or_return
	case '[':
		parse_array(parser) or_return
	case '"':
		parse_string(parser) or_return
	case '0' ..= '9', '-':
		parse_number(parser) or_return
	case:
		parse_keyword(parser) or_return
	}

	return {}
}

@(require_results)
parse_keyword :: proc(parser: ^Parser) -> Maybe(Json_Error) {
	index := 0
	outer: for len(parser.data) > index {
		switch parser.data[index] {
		case 'a' ..= 'z', 'A' ..= 'Z':
		case:
			break outer
		}
		index += 1
	}

	parser.column += index

	switch string(parser.data[:index]) {
	case "true", "false", "null":
	case:
		return error(
			parser,
			.Invalid_Keyword,
			fmt.tprintf("'%s' is not a valid keyword.", string(parser.data[:index])),
		)
	}

	parser.data^ = parser.data[index:]
	return {}
}

@(require_results)
parse_object :: proc(parser: ^Parser) -> Maybe(Json_Error) {
	_ = expect(parser, '{') or_return
	skip_whitespace(parser) or_return
	if (match(parser, '}') or_return) do return {}

	for {
		parse_member(parser) or_return
		if !(match(parser, ',') or_return) do break
	}

	_ = expect(parser, '}') or_return
	return {}
}

@(require_results)
parse_member :: proc(parser: ^Parser) -> Maybe(Json_Error) {
	skip_whitespace(parser) or_return
	parse_string(parser) or_return
	skip_whitespace(parser) or_return
	_ = expect(parser, ':') or_return
	parse_element(parser) or_return
	return {}
}

@(require_results)
skip_whitespace :: proc(parser: ^Parser) -> Maybe(Json_Error) {
	if len(parser.data) == 0 do return {}
	for {
		switch peek(parser) or_return {
		case 0x0020, 0x000A, 0x000D, 0x0009:
			_ = advance(parser) or_return

		case:
			return {}
		}
	}
}

@(require_results)
parse_array :: proc(parser: ^Parser) -> Maybe(Json_Error) {
	_ = expect(parser, '[') or_return
	skip_whitespace(parser) or_return
	if match(parser, ']') or_return do return {}

	for {
		parse_element(parser) or_return
		if !(match(parser, ',') or_return) do break
	}

	_ = expect(parser, ']') or_return
	return {}
}

@(require_results)
parse_string :: proc(parser: ^Parser) -> Maybe(Json_Error) {
	_ = expect(parser, '"') or_return

	for !(match(parser, '"') or_return) {
		switch char := peek(parser) or_return; char {
		// Technically non spec-compliant since we only support ASCII
		case '\\':
			parse_escape(parser) or_return
		case 0x20 ..= 127:
			_ = advance(parser) or_return
		case:
			return error(
				parser,
				.Invalid_String_Character,
				fmt.tprintf("'%c'(%[0]d) is not a valid string character", char),
			)
		}
	}

	return {}
}

@(require_results)
parse_escape :: proc(parser: ^Parser) -> Maybe(Json_Error) {
	_ = expect(parser, '\\') or_return
	switch char := peek(parser) or_return; char {
	case '"', '\\', '/', 'b', 'f', 'n', 'r', 't':
		_ = advance(parser) or_return
	case 'u':
		_ = advance(parser) or_return
		parse_hex(parser) or_return
		parse_hex(parser) or_return
		parse_hex(parser) or_return
		parse_hex(parser) or_return
	case:
		return error(
			parser,
			.Invalid_Escape,
			fmt.tprintf("'%v' is not a valid escape character", char),
		)
	}
	return {}
}

@(require_results)
parse_hex :: proc(parser: ^Parser) -> Maybe(Json_Error) {
	switch char := peek(parser) or_return; char {
	case 'a' ..= 'f', 'A' ..= 'F', '0' ..= '9':
		_ = advance(parser) or_return
		return {}
	case:
		return error(
			parser,
			.Invalid_Hex_Digit,
			fmt.tprintf("'%v' is not a valid hex digit", char),
		)
	}

}

@(require_results)
parse_number :: proc(parser: ^Parser) -> Maybe(Json_Error) {
	parse_integer(parser) or_return
	parse_fraction(parser) or_return
	parse_exponent(parser) or_return

	return {}
}

@(require_results)
parse_integer :: proc(parser: ^Parser) -> Maybe(Json_Error) {
	if (peek(parser) or_return) == '-' do _ = advance(parser) or_return

	if (peek(parser) or_return) == '0' {
		_ = advance(parser) or_return
		return {}
	}

	return parse_digits(parser)
}

@(require_results)
parse_fraction :: proc(parser: ^Parser) -> Maybe(Json_Error) {
	if match(parser, '.') or_return {
		return parse_digits(parser)
	}

	return {}
}

@(require_results)
parse_exponent :: proc(parser: ^Parser) -> Maybe(Json_Error) {
	if (match(parser, 'E') or_return) || (match(parser, 'e') or_return) {
		_ = (match(parser, '+') or_return) || (match(parser, '-') or_return)
		return parse_digits(parser)
	}

	return {}
}

@(require_results)
parse_digits :: proc(parser: ^Parser) -> Maybe(Json_Error) {
	for {
		switch peek(parser) or_return {
		case '0' ..= '9':
			_ = advance(parser) or_return
		case:
			return {}
		}
	}
}

@(require_results)
match :: proc(parser: ^Parser, char: byte) -> (_val: bool, _err: Maybe(Json_Error)) {
	if (peek(parser) or_return) != char do return false, {}
	_ = advance(parser) or_return
	return true, {}
}

@(require_results)
expect :: proc(parser: ^Parser, char: byte) -> (_val: byte, _err: Maybe(Json_Error)) {
	if val := peek(parser) or_return; val != char {
		return 0, error(
			parser,
			.Expectation_Failed,
			fmt.tprintf("Expected %c but received %c.", char, val),
		)
	}

	return advance(parser)
}

@(require_results)
advance :: proc(parser: ^Parser) -> (_val: byte, _err: Maybe(Json_Error)) {
	value := peek(parser) or_return
	parser.data^ = parser.data[1:]
	parser.column += 1
	if value == '\n' {
		parser.line += 1
		parser.column = 0
	}
	return value, {}
}

@(require_results)
peek :: proc(parser: ^Parser, loc := #caller_location) -> (byte, Maybe(Json_Error)) {
	if len(parser.data) == 0 {
		return 0, error(
			parser,
			.Unexpected_End_Of_File,
			"Tried to read past the end of the file.",
			loc = loc,
		)
	}

	return parser.data[0], {}
}

error :: proc(
	parser: ^Parser,
	type: Json_Error_Type,
	message: string,
	loc := #caller_location,
) -> Json_Error {
	return {type = type, message = message, line = parser.line, column = parser.column, loc = loc}
}
