// SPDX-License-Identifier: MIT
//! Random passwords from the OS random source (no external word list).
//! Every generated password contains a lowercase
//! letter, an uppercase letter, a digit and a symbol. Characters are picked by
//! rejection sampling, so every character of the alphabet is equally likely.
use crate::{random_bytes, CryptoError, Result};
use zeroize::Zeroizing;

const LOWER: &str = "abcdefghijkmnopqrstuvwxyz";
const UPPER: &str = "ABCDEFGHJKLMNPQRSTUVWXYZ";
const DIGITS: &str = "23456789";
const SYMBOLS: &str = "!#$%&*+-=?@_~";

/// Well-known passwords: a password containing one is weak (shared by the
/// generator and the notes policy).
pub const COMMON_PASSWORDS: &[&str] = &["password", "passw0rd", "qwerty", "123456", "111111", "letmein", "admin", "welcome",
    "iloveyou", "monkey", "dragon", "пароль", "йцукен", "qwertyuiop", "abc123", "000000"];

/// The 16 entries above caught too little. These are bases of passwords
/// that top every leak (English, Russian, transliterated). A password built on one is weak
/// when less than 8 characters remain without it ("Spartak2024!!"); a long phrase that merely
/// contains such a word is not.
const COMMON_BASES: &[&str] = &[
    "password", "iloveyou", "princess", "sunshine", "football", "baseball", "superman", "batman", "trustno1",
    "shadow", "master", "michael", "jennifer", "jordan", "hunter", "ranger", "buster", "soccer", "hockey",
    "charlie", "killer", "starwars", "whatever", "freedom", "computer", "internet", "samsung", "google",
    "secret", "dragon", "monkey", "letmein", "welcome", "admin", "login", "access", "flower", "cookie",
    "pepper", "ginger", "summer", "winter", "spring", "autumn", "orange", "banana", "chocolate", "pokemon",
    "naruto", "minecraft", "fortnite", "liverpool", "chelsea", "arsenal", "barcelona", "realmadrid",
    "juventus", "mustang", "ferrari", "porsche", "mercedes", "yankees", "lakers", "cowboys", "maverick",
    "matrix", "hello", "zaq12wsx", "1q2w3e4r", "1qaz2wsx", "qazwsx", "nicole", "daniel", "andrew", "thomas",
    "jessica", "ashley", "amanda", "michelle", "tigger", "purple", "silver", "golden", "diamond", "angel",
    "family", "forever", "lovely", "babygirl", "beautiful", "friends", "london", "paris", "berlin",
    "paranoic", "123123", "121212", "654321", "696969", "112233", "123321", "987654", "147258", "159753",
    "пароль", "любовь", "привет", "солнышко", "солнце", "котик", "котенок", "зайка", "наташа", "настя",
    "максим", "дмитрий", "андрей", "александр", "спартак", "зенит", "цска", "россия", "москва", "питер",
    "украина", "родина", "мамочка", "секрет", "счастье", "компьютер",
    "parol", "lubov", "lyubov", "privet", "solnyshko", "natasha", "nastya", "maksim", "dmitriy", "andrey",
    "aleksandr", "spartak", "zenit", "rossiya", "russia", "moskva", "moscow", "kotik", "zaika", "schastie",
];
/// Keyboard rows and columns (Latin, digits, Russian), walked either way.
const KEYBOARD: &[&str] = &["1234567890", "qwertyuiop", "asdfghjkl", "zxcvbnm", "1qaz2wsx3edc4rfv5tgb6yhn7ujm8ik9ol0p",
    "qazwsxedcrfvtgbyhnujmikolp", "йцукенгшщзхъ", "фывапролджэ", "ячсмитьбю"];

/// "p@ssw0rd" → "password" (two readings of 1: i and l).
fn unleet(text: &str, one: char) -> String {
    text.chars().map(|c| match c {
        '0' => 'o', '1' => one, '3' => 'e', '4' => 'a', '5' => 's', '7' => 't', '8' => 'b', '9' => 'g',
        '@' => 'a', '$' => 's', '!' => 'i', '|' => 'l', other => other,
    }).collect()
}
/// English typed with the Russian layout ("зфыыцщкв" → "password").
fn from_russian_layout(text: &str) -> String {
    const RU: &str = "йцукенгшщзхъфывапролджэячсмитьбю";
    const EN: &str = "qwertyuiop[]asdfghjkl;'zxcvbnm,.";
    text.chars().map(|c| RU.chars().position(|r| r == c).and_then(|i| EN.chars().nth(i)).unwrap_or(c)).collect()
}
/// Characters left once `part` (its first occurrence) is taken out.
fn left_without(text: &str, part: &str) -> usize {
    text.find(part).map_or(usize::MAX, |at| text[..at].chars().count() + text[at + part.len()..].chars().count())
}
/// Longest run of 4+ neighbouring keys in `text`.
fn keyboard_walk(text: &str) -> Option<String> {
    let chars: Vec<char> = text.chars().collect();
    let mut best: Option<String> = None;
    for row in KEYBOARD {
        for line in [row.to_string(), row.chars().rev().collect::<String>()] {
            for start in 0..chars.len() {
                let mut end = start;
                while end < chars.len() && line.contains(&chars[start..=end].iter().collect::<String>()) { end += 1; }
                if end - start >= 4 && best.as_ref().is_none_or(|b| b.chars().count() < end - start) {
                    best = Some(chars[start..end].iter().collect());
                }
            }
        }
    }
    best
}

pub fn contains_common(password: &str) -> bool {
    let lower = password.to_lowercase();
    if COMMON_PASSWORDS.iter().any(|c| lower.contains(c)) { return true; }
    let russian = from_russian_layout(&lower);
    let forms = [unleet(&lower, 'i'), unleet(&lower, 'l'), unleet(&russian, 'i'), unleet(&russian, 'l'), lower.clone(), russian];
    forms.iter().any(|form| {
        COMMON_PASSWORDS.iter().any(|c| form.contains(c))
            || COMMON_BASES.iter().any(|base| left_without(form, base) < 8)
            || keyboard_walk(form).is_some_and(|walk| walk.chars().count() >= 6 || left_without(form, &walk) < 8)
    })
}
/// The same character three times in a row, or very few distinct characters for a short password.
pub fn has_repeats(chars: &[char]) -> bool {
    let distinct = { let mut d = chars.to_vec(); d.sort_unstable(); d.dedup(); d.len() };
    chars.windows(3).any(|w| w[0] == w[1] && w[1] == w[2])
        || (chars.len() >= 4 && distinct < 12 && distinct * 2 < chars.len())
}
/// A run of four like "1234", "abcd" or "dcba".
pub fn has_sequence(chars: &[char]) -> bool {
    chars.windows(4).any(|w| (0..3).all(|i| (w[i + 1] as i64 - w[i] as i64) == 1)
        || (0..3).all(|i| (w[i + 1] as i64 - w[i] as i64) == -1))
}

fn uniform(below: usize) -> Result<usize> {
    let limit = 256 - 256 % below;
    loop {
        let mut raw = [0u8; 1];
        random_bytes(&mut raw)?;
        if (raw[0] as usize) < limit { return Ok(raw[0] as usize % below); }
    }
}

fn uniform_u16(below: usize) -> Result<usize> {
    let limit = 65_536 - (65_536 % below);
    loop {
        let mut raw = [0u8; 2];
        random_bytes(&mut raw)?;
        let v = usize::from(u16::from_le_bytes(raw));
        if v < limit { return Ok(v % below); }
    }
}

/// A `length`-character password (12..=64) with all four kinds of characters.
/// Look-alike characters (l, I, O, 0, 1) are left out for readability.
pub fn generate_password(length: usize) -> Result<Zeroizing<String>> {
    if !(12..=64).contains(&length) { return Err(CryptoError::InvalidInput); }
    let groups = [LOWER, UPPER, DIGITS, SYMBOLS];
    let all: Vec<char> = groups.concat().chars().collect();
    loop {
        let mut picked = Zeroizing::new(Vec::with_capacity(length));
        for _ in 0..length { picked.push(all[uniform(all.len())?]); }
        // The same acceptance as the notes policy: every kind, nothing well
        // known, no repeats or runs, so a generated password is always Strong.
        let candidate = Zeroizing::new(picked.iter().collect::<String>());
        if groups.iter().all(|g| picked.iter().any(|c| g.contains(*c))) && !contains_common(&candidate)
            && !has_repeats(&picked) && !has_sequence(&picked) {
            return Ok(candidate);
        }
    }
}

/// High-entropy Diceware passphrase from the curated 1024-word list (10 bits per word).
/// `words` must be in `5..=12` (7 words = 70 bits of pure OS CSPRNG entropy).
pub fn generate_diceware_passphrase(words: usize, separator: char) -> Result<Zeroizing<String>> {
    if !(5..=12).contains(&words) || separator.is_control() {
        return Err(CryptoError::InvalidInput);
    }
    let list = &crate::wordlist::WORDLIST;
    loop {
        let mut out = Zeroizing::new(String::with_capacity(words * 6));
        for i in 0..words {
            if i > 0 { out.push(separator); }
            out.push_str(list[uniform_u16(list.len())?]);
        }
        let chars: Vec<char> = out.chars().collect();
        if !contains_common(&out) && !has_repeats(&chars) && !has_sequence(&chars) {
            return Ok(out);
        }
    }
}

/// Kept for the bridge contract: `words` (4..=10) selects the length, 3 characters per word.
pub fn generate_passphrase(words: usize, _separator: char) -> Result<Zeroizing<String>> {
    if !(4..=10).contains(&words) { return Err(CryptoError::InvalidInput); }
    generate_password((words * 3).max(12))
}


