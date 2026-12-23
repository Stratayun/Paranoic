//! Developer tool: send files to a device that shows a receive code.
//! `cargo run -p paranoic-transfer --example send -- '<paranoic-transfer:...>' file...`
#![allow(clippy::unwrap_used, clippy::expect_used)]
use std::sync::atomic::AtomicBool;
fn main() {
    let mut args = std::env::args().skip(1);
    let offer = paranoic_transfer::Offer::parse(&args.next().expect("code")).expect("not a transfer code");
    assert_eq!(offer.mode, paranoic_transfer::Mode::Receive, "this code expects files from its own device");
    let files: Vec<_> = args.map(|path| {
        let file = std::fs::File::open(&path).expect("open");
        let size = file.metadata().unwrap().len();
        let name = std::path::Path::new(&path).file_name().unwrap().to_string_lossy().into_owned();
        paranoic_transfer::Outgoing { name, size, reader: Box::new(file) }
    }).collect();
    let stop = AtomicBool::new(false);
    let mut session = paranoic_transfer::connect(&offer, &stop).expect("connect");
    let stored = paranoic_transfer::send(&mut session, files, &mut |p, name| eprintln!("{}/{} {name}", p.files_done, p.files_total), &stop).expect("send");
    println!("stored by the other device: {stored}");
}
