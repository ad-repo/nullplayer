// content_json.h
//
// Phase 17 M1: the json-taking half of the content layer (parsers and the generic field walker).
// json_fwd.hpp is not part of the single-header vendored nlohmann, so this header includes <nlohmann/json.hpp>.
// Only content*.cpp and tests include it; public headers (content.h, bind.h) stay free of nlohmann.
#pragma once

#include "dance/content.h"
#include <nlohmann/json.hpp>

namespace dance {

// The generic walker: checks a whole document against KnownFields(k). Adds UNKNOWN_FIELD, MISSING_FIELD,
// WRONG_TYPE and NONFINITE. Does not descend into a node that is unknown or of the wrong type.
void ValidateFields(EntityKind k, const nlohmann::json& j, const std::string& file, Diagnostics* d);

// Parses text (UTF-8, optional BOM). PARSE_ERROR on bad JSON; TOO_LARGE if depth > 16 or text > 1 MB.
bool ParseJsonText(const std::string& text, const std::string& file, nlohmann::json* out, Diagnostics* d);

// Both return true when this call added no diagnostics. *out is always filled (defaults for bad or missing values).
bool ParseIndex(const nlohmann::json& j, const std::string& file, ContentIndex* out, Diagnostics* d);
bool ParseTuning(const nlohmann::json& j, const std::string& file, Tuning* out, Diagnostics* d);

bool CheckSchemaVersion(const nlohmann::json& j, const std::string& file, Diagnostics* d);   // 4.1 rules

// Same contract as ParseIndex: walker first, then value checks; *out is always filled (defaults for bad values).
bool ParseStyle(const nlohmann::json& j, const std::string& file, Style* out, Diagnostics* d);

bool ParseCharacter(const nlohmann::json& j, const std::string& file, Character* out, Diagnostics* d);

// Same contract as ParseStyle: walker first, then value checks; *out is always filled (defaults for bad values).
bool ParseMotion(const nlohmann::json& j, const std::string& file, Motion* out, Diagnostics* d);
bool ParsePhrase(const nlohmann::json& j, const std::string& file, Phrase* out, Diagnostics* d);

}  // namespace dance
