use spacey_core::cleaner::{CleanOptions, human_bytes, run_clean_with_options};

fn main() {
    let dry_run = std::env::args().any(|arg| arg == "--dry-run" || arg == "-n");
    let report = run_clean_with_options(CleanOptions { dry_run });

    println!("{}", report.summary());
    for category in &report.categories {
        println!(
            "- {}: {}, {} items",
            category.name,
            human_bytes(category.bytes),
            category.item_count
        );
    }

    if !report.warnings.is_empty() {
        println!("\nWarnings:");
        for warning in &report.warnings {
            println!("- {warning}");
        }
    }
}
