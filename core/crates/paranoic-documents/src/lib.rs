//! Bounded document and archive services. Invoke off the UI thread.
mod text;
mod archive;
mod zip_guard;
mod other_archives;
mod sevenz_guard;
pub use other_archives::{SevenZipService, CodecLimits};
pub mod sevenz_isolated;
pub use sevenz_isolated::{IsolatedArchive, IsolatedSevenZip};
mod publication;
mod extraction;
mod office;
mod office_write;
pub use office_write::{may_be_own_office, office_text, writable_office_kind, write_office};
pub mod budget;
pub use budget::{BudgetLease, DocumentOpKind, DocumentResourceBudget};
pub mod metadata;
pub use metadata::{
    CustomMetadata, DocumentMetadata, MetadataStripMode, read_document_metadata,
    strip_document_metadata, strip_document_metadata_with_mode, supports_metadata,
    write_document_metadata, write_document_metadata_with_mode,
};
pub mod metadata_isolated;
pub use metadata_isolated::{MetadataOperation, inspect_isolated, replace_isolated, strip_isolated};
pub mod incoming;
pub use incoming::{IncomingFileReport, IncomingVerdict, MAX_INCOMING_BYTES, inspect_incoming_file, sanitize_incoming_name};
mod media;
pub mod image_isolated;
#[cfg(all(unix, feature = "pdf"))]
#[doc(hidden)]
pub mod ocr_worker;
pub mod scan;
pub use media::{sniff, decode_image, thumbnail_image, thumbnail_rgba, cached_thumbnail, cached_thumbnail_with, MediaKind, MediaType, ImageLimits, DecodedImage, ThumbnailKey, ThumbnailCache, MediaStream};
pub mod office_isolated;
pub use office_isolated::open_office_isolated;
pub use office::{open_office, open_office_location, read_office_location, OfficeLimits, OfficeKind, OfficeView, WordView, WorkbookView, SheetView, Block, Run};
pub use extraction::{ExtractedFile, PreparedExtraction};
pub use publication::{prepare_bytes, ArchiveOutput, PreparedArtifact};
pub use text::{TextDocument, TextEncoding};
pub use archive::{ZipService, ArchiveLimits, ArchiveEntry, ZipSource, PASSWORD_REQUIRED, WRONG_PASSWORD, is_password_required, is_wrong_password, any_encrypted};
pub use paranoic_core::{CoreError, ErrorCode, Result};

#[cfg(feature = "pdf")]
pub mod pdf;
pub mod pdf_client;
pub mod worker_process;

