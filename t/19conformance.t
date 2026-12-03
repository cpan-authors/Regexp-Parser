use strict;
use warnings;
use Test::More;
use Regexp::Parser;

# Conformance test: compare Regexp::Parser against Perl's own regex compiler.
# For each pattern:
#   1. Does Perl accept it?  (eval { qr/(?:$pat)/ })
#   2. Does Regexp::Parser accept it?  ($r->regex($pat))
#   3. When both accept, does $r->qr() match the same strings as the original?
#
# This catches divergences where the parser silently misparses valid syntax
# or where qr() reconstruction produces different matching behavior.

my $r = Regexp::Parser->new;

# --- Test data ---
# Each entry: [ pattern, [ test_strings... ] ]
# test_strings are checked for match equivalence between qr/$pat/ and $r->qr()

my @valid_patterns = (
  # Literals
  [ 'abc',                  ['abc', 'xabcx', 'ab', ''] ],
  [ 'hello world',         ['hello world', 'helloworld'] ],

  # Anchors
  [ '^abc',                ['abc', 'xabc'] ],
  [ 'abc$',                ['abc', 'abcx'] ],
  [ '^abc$',               ['abc', 'abcx', 'xabc'] ],
  [ '\\bword\\b',          ['a word here', 'sword', 'wordy'] ],
  [ '\\Boo\\B',            ['voodoo', 'oo', 'foo'] ],

  # Quantifiers
  [ 'a+',                  ['a', 'aaa', 'b', ''] ],
  [ 'a*',                  ['', 'a', 'aaa', 'b'] ],
  [ 'a?',                  ['', 'a', 'aa'] ],
  [ 'a{3}',               ['aaa', 'aa', 'aaaa'] ],
  [ 'a{2,4}',             ['a', 'aa', 'aaa', 'aaaa', 'aaaaa'] ],
  [ 'a{3,}',              ['aa', 'aaa', 'aaaa'] ],
  [ 'a+?',                ['a', 'aaa'] ],
  [ 'a*?',                ['', 'a'] ],
  [ 'a??',                ['', 'a'] ],
  [ 'a{2,4}?',            ['aa', 'aaaa'] ],
  [ 'a++',                ['a', 'aaa', 'b'] ],
  [ 'a*+',                ['', 'a', 'aaa'] ],
  [ 'a?+',                ['', 'a', 'aa'] ],

  # Dot
  [ '.',                   ['a', "\n", ''] ],
  [ 'a.b',                ['acb', 'ab', "a\nb"] ],

  # Character classes
  [ '[abc]',              ['a', 'b', 'c', 'd', ''] ],
  [ '[a-z]',              ['a', 'm', 'z', 'A', '0'] ],
  [ '[^abc]',             ['a', 'd', '0', ''] ],
  [ '[a-zA-Z0-9]',        ['a', 'Z', '5', '!'] ],
  [ '[\\w]',              ['a', '0', '_', ' '] ],
  [ '[\\d]',              ['0', '9', 'a'] ],
  [ '[\\s]',              [' ', "\t", 'a'] ],
  [ '[[:alpha:]]',        ['a', 'Z', '0', '!'] ],
  [ '[[:digit:]]',        ['0', '9', 'a'] ],
  [ '[[:^digit:]]',       ['a', '0'] ],

  # Shorthand
  [ '\\w+',               ['abc', '___', '!!!'] ],
  [ '\\d+',               ['123', 'abc'] ],
  [ '\\s+',               ['  ', "\t\n", 'abc'] ],
  [ '\\W',                ['!', 'a'] ],
  [ '\\D',                ['a', '1'] ],
  [ '\\S',                ['a', ' '] ],

  # Alternation
  [ 'cat|dog',            ['cat', 'dog', 'bird', 'catdog'] ],
  [ 'a|b|c',             ['a', 'b', 'c', 'd'] ],
  [ 'foo|bar|baz',       ['foo', 'bar', 'baz', 'qux'] ],

  # Groups — non-capturing
  [ '(?:abc)+',           ['abc', 'abcabc', 'ab'] ],
  [ '(?:a|b)c',          ['ac', 'bc', 'cc'] ],

  # Groups — capturing
  [ '(abc)',              ['abc', 'xabcx', 'ab'] ],
  [ '(a)(b)(c)',          ['abc', 'ab', ''] ],
  [ '(a+)(b+)',           ['aabb', 'ab', 'ba'] ],

  # Backreferences
  [ '(a)\\1',             ['aa', 'ab', 'a'] ],
  [ '(\\w+) \\1',         ['the the', 'the that'] ],

  # Escape sequences
  [ '\\t',                ["\t", 't', ' '] ],
  [ '\\n',                ["\n", 'n', ' '] ],
  [ '\\r',                ["\r", 'r'] ],
  [ '\\x41',              ['A', 'a', 'x41'] ],
  [ '\\x{41}',            ['A', 'B'] ],
  [ '\\cA',               ["\x01", 'A'] ],
  [ '\\a',                ["\a", 'a'] ],
  [ '\\e',                ["\e", 'e'] ],
  [ '\\f',                ["\f", 'f'] ],
  [ '\\0',                ["\0", '0'] ],

  # Assertions — lookahead
  [ 'foo(?=bar)',         ['foobar', 'foobaz', 'foo'] ],
  [ 'foo(?!bar)',         ['foobaz', 'foobar', 'foo'] ],

  # Assertions — lookbehind
  [ '(?<=foo)bar',        ['foobar', 'bazbar', 'bar'] ],
  [ '(?<!foo)bar',        ['bazbar', 'foobar', 'bar'] ],

  # Flags — inline
  [ '(?i)abc',            ['abc', 'ABC', 'Abc'] ],
  [ '(?i:abc)def',        ['abcdef', 'ABCdef', 'ABCDef'] ],
  [ '(?-i)abc',           ['abc', 'ABC'] ],
  [ '(?s)a.b',            ["a\nb", 'axb'] ],
  [ '(?m)^abc',           ["x\nabc", 'abc'] ],
  [ '(?x)a b c',          ['abc', 'a b c'] ],
  [ '(?xi)A B C',         ['abc', 'ABC', 'a b c'] ],

  # Unicode properties
  [ '\\p{Digit}',         ['0', 'a'] ],
  [ '\\P{Digit}',         ['a', '0'] ],
  [ '\\p{Alpha}',         ['a', '0'] ],
  [ '\\p{Lu}',            ['A', 'a', '0'] ],
  [ '\\p{Ll}',            ['a', 'A', '0'] ],

  # Named characters
  [ '\\N{LATIN SMALL LETTER A}', ['a', 'b'] ],

  # Perl 5.10+ features
  [ '(?<name>abc)',       ['abc', 'def'] ],
  [ '(?<x>\\w+) \\k<x>', ['the the', 'the that'] ],
  [ '(?P<name>abc)',      ['abc', 'def'] ],

  # Atomic groups
  [ '(?>abc)',            ['abc', 'ab'] ],
  [ '(?>a+)b',           ['aab', 'ab', 'b'] ],

  # Conditionals
  [ '(a)?(?(1)b|c)',     ['ab', 'c', 'ac', 'b'] ],

  # Backtracking control verbs
  [ 'a(*FAIL)',           ['a', ''] ],
  [ '(?:a(*ACCEPT)|b)',   ['a', 'b', 'c'] ],

  # \o{} octal
  [ '\\o{101}',           ['A', 'B'] ],
  [ '\\o{60}',            ['0', '1'] ],

  # Recursive patterns
  [ '(?R)',               [] ],
  [ '(?1)',               [] ],

  # \K (keep)
  [ 'foo\\Kbar',          ['foobar', 'bar', 'foo'] ],

  # Branch reset
  [ '(?|(a)|(b))',        ['a', 'b', 'c'] ],

  # Non-greedy + possessive with braces
  [ 'a{2,3}?',           ['aa', 'aaa'] ],
  [ 'a{2,3}+',           ['aa', 'aaa', 'a'] ],

  # Comments
  [ '(?#comment)abc',     ['abc', 'comment'] ],

  # Nested groups
  [ '((a)(b))',           ['ab', 'a', 'b'] ],
  [ '(?:(?:a))',          ['a', 'b'] ],
);

# Patterns that Perl rejects — parser should also reject (or at least not crash)
my @invalid_patterns = (
  '(?>',
  '(?<>a)',
  '(?P<>a)',
  '[',
  '(?',
  '(a',
  'a)',
  '[z-a]',
  '\\',
  '(?{)',
);

# Known reject-conformance gaps (open PRs):
# - *, +, ? : RPe_EQUANT deferred to tree-building pass (PR #53)
# - (?<=a+) : variable-length lookbehind not yet validated (PR #54)
my @known_accept_divergences = (
  [ '*',        'RPe_EQUANT deferred to pass 2' ],
  [ '+',        'RPe_EQUANT deferred to pass 2' ],
  [ '?',        'RPe_EQUANT deferred to pass 2' ],
  [ '(?<=a+)',  'variable-length lookbehind validation' ],
);

# Known qr() bugs (open PRs):
my @known_qr_bugs = (
  '(?|(a)|(b))',  # branch_reset missing on() method (PR #36)
);

# --- Phase 1: Valid-pattern accept/reject conformance ---

subtest 'valid patterns — parser accepts what Perl accepts' => sub {
  for my $entry (@valid_patterns) {
    my ($pat, $strings) = @$entry;
    my $perl_ok = eval {
      no warnings 'regexp';
      use re 'eval';
      my $qr = qr/(?:$pat)/;
      1;
    };
    next unless $perl_ok;

    my $parser_ok = $r->regex($pat);
    ok($parser_ok, "accept: $pat")
      or diag "  Perl accepts qr/(?:$pat)/ but Regexp::Parser rejects it"
            . ($r->errmsg ? ": " . $r->errmsg : "");
  }
};

# --- Phase 2: Invalid-pattern reject conformance ---

subtest 'invalid patterns — parser rejects what Perl rejects' => sub {
  for my $pat (@invalid_patterns) {
    my $perl_ok = eval {
      no warnings 'regexp';
      my $qr = qr/(?:$pat)/;
      1;
    };
    next if $perl_ok;

    my $parser_ok = eval { $r->regex($pat); 1 };
    my $errnum = $r->errnum;

    ok(!$parser_ok || $errnum,
       "reject: $pat")
      or diag "  Perl rejects qr/(?:$pat)/ but Regexp::Parser accepts it";
  }
};

subtest 'known reject divergences (TODO)' => sub {
  for my $entry (@known_accept_divergences) {
    my ($pat, $reason) = @$entry;
    my $perl_ok = eval {
      no warnings 'regexp';
      my $qr = qr/(?:$pat)/;
      1;
    };
    next if $perl_ok;

    my $parser_ok = eval { $r->regex($pat); 1 };
    my $errnum = $r->errnum;

  TODO: {
      local $TODO = $reason;
      ok(!$parser_ok || $errnum, "reject: $pat");
    }
  }
};

# --- Phase 3: qr() match equivalence ---

subtest 'qr() match equivalence — reconstructed regex matches same strings' => sub {
  for my $entry (@valid_patterns) {
    my ($pat, $strings) = @$entry;
    next unless $strings && @$strings;

    my $perl_qr = eval {
      no warnings 'regexp';
      use re 'eval';
      qr/(?:$pat)/;
    };
    next unless $perl_qr;

    my $ok = $r->regex($pat);
    next unless $ok;

    my $is_known_qr_bug = grep { $_ eq $pat } @known_qr_bugs;
    my $parser_qr = eval {
      no warnings 'regexp';
      use re 'eval';
      $r->qr;
    };
    unless ($parser_qr) {
      if ($is_known_qr_bug) {
      TODO: {
          local $TODO = "known qr() bug";
          fail("qr() for: $pat");
        }
      }
      else {
        fail("qr() for: $pat");
        diag "  qr() failed: $@";
      }
      next;
    }

    my @mismatches;
    for my $str (@$strings) {
      my $perl_match   = ($str =~ $perl_qr)   ? 1 : 0;
      my $parser_match = ($str =~ $parser_qr) ? 1 : 0;
      if ($perl_match != $parser_match) {
        my $show = $str;
        $show =~ s/\n/\\n/g;
        $show =~ s/\t/\\t/g;
        $show =~ s/\r/\\r/g;
        $show =~ s/([\x00-\x1f])/sprintf("\\x%02x", ord($1))/ge;
        push @mismatches, sprintf(
          "'%s': perl=%s parser=%s",
          $show,
          $perl_match ? 'match' : 'no',
          $parser_match ? 'match' : 'no',
        );
      }
    }

    ok(!@mismatches, "equiv: $pat")
      or diag "  mismatches:\n" . join("\n", map "    $_", @mismatches)
            . "\n  perl_qr:   $perl_qr"
            . "\n  parser_qr: $parser_qr";
  }
};

done_testing;
