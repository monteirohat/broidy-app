//! The catalog of shapes, as it's downloaded: the engine reads it, and
//! says which shapes there are to use.

use broidy_engine::shapes::catalog::{Catalog, Names};
use std::collections::HashMap;

/// A group of the catalog's shapes: what it goes by, and what it's
/// called in each language (by language tag: `en`, `pt-BR`).
#[derive(uniffi::Record, Clone, Debug, PartialEq)]
pub struct CatalogGroupRead {
    pub id: String,
    pub titles: HashMap<String, String>,
}

/// A shape of the catalog: what it goes by, its group, what it's called
/// in each language, and the way round it, kept as "x,y x,y" in
/// ten-thousandths of a box one unit a side about zero, y down.
#[derive(uniffi::Record, Clone, Debug, PartialEq)]
pub struct CatalogShapeRead {
    pub id: String,
    pub group: String,
    pub titles: HashMap<String, String>,
    pub outline: String,
}

/// The catalog: its groups and its shapes, in the order they're shown.
#[derive(uniffi::Record, Clone, Debug, PartialEq)]
pub struct ShapeCatalogRead {
    pub groups: Vec<CatalogGroupRead>,
    pub shapes: Vec<CatalogShapeRead>,
}

fn names(said: &Names) -> HashMap<String, String> {
    said.iter().map(|(tag, name)| (tag.clone(), name.clone())).collect()
}

/// The catalog of shapes in `json` (its `index.json`), with only the
/// shapes there are to use: none, of what isn't a catalog.
#[uniffi::export]
pub fn shape_catalog(json: Vec<u8>) -> Option<ShapeCatalogRead> {
    let catalog = Catalog::read(&json).ok()?;
    Some(ShapeCatalogRead {
        groups: (catalog.groups.iter())
            .map(|group| CatalogGroupRead { id: group.id.clone(), titles: names(&group.title) })
            .collect(),
        shapes: (catalog.shapes.iter())
            .map(|shape| CatalogShapeRead {
                id: shape.id.clone(),
                group: shape.group.clone(),
                titles: names(&shape.title),
                outline: shape.outline.clone(),
            })
            .collect(),
    })
}

/// What a name is in `language` (`pt-BR`), of what it's called in each:
/// in it, or the nearest there is (another of its kind, or English).
#[uniffi::export]
pub fn catalog_title(titles: HashMap<String, String>, language: String) -> String {
    let said: Names = titles.into_iter().collect();
    broidy_engine::shapes::catalog::said_in(&said, &language).to_string()
}
