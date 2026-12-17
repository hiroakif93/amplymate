progress_start <- function(script) {
  log_dir <- file.path(Sys.getenv("BASE_PATH", "."), "LOGs")
  dir.create(log_dir, recursive = TRUE, showWarnings = FALSE)
  progress_logfile <<- file.path(log_dir, paste0(script, ".out"))
  progress_failed <<- file.path(log_dir, paste0(script, ".failed"))
  progress_managed <<- Sys.getenv("AMPLYMATE_LOG_MANAGED") == "1"
  if (progress_managed) {
    progress_connection <<- stdout()
  } else {
  progress_connection <<- file(progress_logfile, open = "at")
  sink(progress_connection, split = TRUE)
  sink(progress_connection, type = "message")
    options(error = function() {
      flush(progress_connection)
      cat(sprintf("Failed---%s | %s | exit=1\n", format(Sys.time(), "%Y-%m-%d %H:%M:%S"), script),
          geterrmessage(), paste(capture.output(traceback(2)), collapse = "\n"), "\n",
          file = progress_failed, append = TRUE)
    })
  }
  cat(sprintf("Start---%s | %s\n", format(Sys.time(), "%Y-%m-%d %H:%M:%S"), script))
  flush.console()
  flush(progress_connection)
  Sys.time()
}
progress_done <- function(label, started, indent = "  ") {
  cat(sprintf("%sDone---%s | %s | elapsed=%.1fs\n", indent,
              format(Sys.time(), "%Y-%m-%d %H:%M:%S"), label,
              as.numeric(difftime(Sys.time(), started, units = "secs"))))
  flush.console()
  flush(progress_connection)
}
progress_batch <- function(batch, total, started) {
  cat(sprintf("  batch=%d/%d | elapsed=%.1fs\n", batch, total,
              as.numeric(difftime(Sys.time(), started, units = "secs"))))
  flush.console()
  flush(progress_connection)
}
progress_command <- function(command, args, ...) {
  flush(progress_connection)
  if (progress_managed) return(system2(command, args, ...))
  diagnostic <- tempfile("amplymate-command-")
  on.exit(unlink(diagnostic))
  command_line <- paste(shQuote(command), paste(args, collapse = " "),
                        "2>&1 | tee -a", shQuote(progress_logfile), shQuote(diagnostic))
  status <- system2("bash", c("-o pipefail -c", shQuote(command_line)), ...)
  if (status != 0L) {
    cat(sprintf("Failed---%s | %s | exit=%s\n", format(Sys.time(), "%Y-%m-%d %H:%M:%S"), command, status),
        paste(readLines(diagnostic, warn = FALSE), collapse = "\n"), "\n",
        file = progress_failed, append = TRUE)
  }
  status
}
progress_system2 <- function(command, args, ...) {
  started <- Sys.time()
  status <- progress_command(command, args, ...)
  if (status != 0L) stop(command, " exited with status ", status)
  progress_done(command, started)
  invisible(status)
}
