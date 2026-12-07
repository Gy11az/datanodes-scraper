import asyncio
import os
import shutil
import tempfile
import time
from urllib.parse import urlparse
from datetime import datetime
from patchright.async_api import async_playwright

# Rich library components for terminal UI
from rich.console import Console
from rich.progress import Progress, BarColumn, TextColumn, TimeElapsedColumn

#--------------[Constants]----------------
INPUT_FILE = "links.txt"
OUTPUT_FILE = "output.txt"

NUM_WORKERS = 4
HEADLESS = False

# Stub window.open: ads die there, the real download never uses it.
INIT_SCRIPT = "window.open = (u) => { try { window.dnOpen(String(u)); } catch(e) {} return null; };"

#--------------[UI & State Manager]--------------
class ScraperUI:
    def __init__(self, total_links):
        self.console = Console()
        self.total = total_links
        self.successful = 0
        self.failed = 0
        self.start_time = time.time()

        self.progress = Progress(
            TextColumn("[bold blue]{task.description}"),
            BarColumn(bar_width=40),
            TextColumn("[progress.percentage]{task.percentage:>3.0f}%"),
            TextColumn("• [green]{task.completed}/{task.total} completed"),
            TimeElapsedColumn(),
            console=self.console
        )
        self.task_id = self.progress.add_task("Extracting", total=self.total)

    def log(self, message: str, style: str = "white"):
        timestamp = datetime.now().strftime("%H:%M:%S")
        self.progress.console.print(f"[{timestamp}] {message}", style=style)

    def complete_link(self, link, success=True, error_msg="", is_retry=False):
        filename = os.path.basename(link) if "/" in link else link
        if success:
            self.successful += 1
            if is_retry:
                self.failed = max(0, self.failed - 1)
            self.log(f"SUCCESS: {filename}", "bold green")
        else:
            if not is_retry:
                self.failed += 1
            reason = f" - {error_msg}" if error_msg else ""
            self.log(f"FAILED: {filename}{reason}", "bold red")

        self.progress.update(self.task_id, completed=self.successful + self.failed)

#--------------[Scraping Logic]--------------
async def get_token(page):
    try:
        return await page.locator("input[name='cf-turnstile-response']").first.input_value()
    except Exception:
        return ""

async def solve_captcha(page, ui, filename):
    """Wait for the Turnstile token; tick the checkbox when the widget demands it."""
    cap = page.locator(".dn-captcha")
    for i in range(24):
        await page.wait_for_timeout(2500)
        if await get_token(page):
            return True
        try:
            if await cap.count() and await cap.first.is_visible():
                box = await cap.first.bounding_box()
                await page.mouse.click(box["x"] + 26, box["y"] + box["height"] * 0.5)
                ui.log(f"TICK: {filename} (attempt {i + 1})", "yellow")
        except Exception:
            pass  # page may navigate mid-wait
    return False

async def arm_shield(context, hits):
    """After the token: record and abort any navigation away from datanodes.to.
    The real download goes through a dlproxy redirect; ads go through window.open."""
    async def shield(route):
        req = route.request
        if req.resource_type == "document" and "datanodes.to" not in urlparse(req.url).netloc:
            if req.url not in hits:
                hits.append(req.url)
            await route.abort()
        else:
            await route.continue_()
    await context.route("**/*", shield)

async def process_link(context, link, ui, is_retry=False):
    filename = os.path.basename(link) if "/" in link else link
    ui.log(f"PROCESSING: {filename}", "cyan")
    page = await context.new_page()
    hits = []
    try:
        await page.goto(link, wait_until="commit", timeout=40000)

        if await page.locator("text=File not found").count():
            ui.complete_link(link, success=False, error_msg="File not found on server", is_retry=is_retry)
            return f"# Failed to extract from {link}: File not found on server"

        # Step 1: 'Continue' on the file page
        await page.click("#method_free", timeout=30000)

        # Step 2: Turnstile (auto-solve or tick the box)
        if not await solve_captcha(page, ui, filename):
            raise Exception("Turnstile token not obtained")

        # Step 3: shield + 'Free download' -> the site redirects to the direct URL
        await arm_shield(context, hits)
        free_btn = page.locator("button:has-text('Free download'), a:has-text('Free download')")
        await free_btn.first.wait_for(state="visible", timeout=30000)
        await free_btn.first.click()

        # The page often dies right after the redirect: use asyncio.sleep,
        # not page.wait_for_timeout, so a closed page doesn't lose the URL.
        for _ in range(12):
            await asyncio.sleep(2.5)
            dl_hits = [u for u in hits if "/download/" in urlparse(u).path]
            if dl_hits:
                ui.complete_link(link, success=True, is_retry=is_retry)
                return dl_hits[0]
        raise Exception("Direct download URL not captured")
    except Exception as e:
        # The page often dies right after the capture: don't lose a URL
        # already recorded by the shield.
        dl_hits = [u for u in hits if "/download/" in urlparse(u).path]
        if dl_hits:
            ui.complete_link(link, success=True, is_retry=is_retry)
            return dl_hits[0]
        error_msg = (str(e).splitlines()[0] if str(e).splitlines() else "unknown error")[:120]
        ui.complete_link(link, success=False, error_msg=error_msg, is_retry=is_retry)
        return f"# Failed to extract from {link}: {error_msg}"
    finally:
        try:
            await page.close()
        except Exception:
            pass
        try:
            await context.unroute("**/*")
        except Exception:
            pass

#--------------[Worker Function]--------------
async def worker(playwright, queue, extracted, ui, worker_id):
    profile = tempfile.mkdtemp(prefix=f"dn-worker{worker_id}-")
    context = await playwright.chromium.launch_persistent_context(
        user_data_dir=profile, channel="chrome", headless=HEADLESS, accept_downloads=True)
    await context.add_init_script(INIT_SCRIPT)
    try:
        await context.expose_binding("dnOpen", lambda src, url: None)
        while True:
            try:
                idx, link = await queue.get()
                try:
                    is_retry = extracted[idx] is not None
                    result = await process_link(context, link, ui, is_retry=is_retry)
                    extracted[idx] = result
                except Exception as e:
                    extracted[idx] = f"# Error in worker {worker_id} for {link}: {e}"
                    ui.complete_link(link, success=False, error_msg=str(e), is_retry=False)
                finally:
                    queue.task_done()
            except asyncio.CancelledError:
                break
    finally:
        try:
            await context.close()
        except Exception:
            pass
        shutil.rmtree(profile, ignore_errors=True)

#--------------[Main Function]--------------
async def main():
    if not os.path.exists(INPUT_FILE):
        print(f"[ERROR] Input file '{INPUT_FILE}' not found.")
        return

    with open(INPUT_FILE, "r", encoding="utf-8") as f:
        links = [line.strip() for line in f if line.strip()]

    if not links:
        print("[ERROR] No links found in input file.")
        return

    ui = ScraperUI(len(links))
    extracted = [None] * len(links)

    ui.progress.console.print("=" * 60, style="bold cyan")
    ui.progress.console.print("               DATANODES EXTRACTOR START", style="bold cyan")
    ui.progress.console.print("=" * 60, style="bold cyan")
    ui.log(f"Found {len(links)} links. Launching {NUM_WORKERS} workers (visible Chrome windows)...")

    with ui.progress:
        async with async_playwright() as p:
            queue = asyncio.Queue()
            for idx, link in enumerate(links):
                await queue.put((idx, link))

            workers = [asyncio.create_task(worker(p, queue, extracted, ui, i + 1))
                       for i in range(NUM_WORKERS)]

            # --- PASS 1: main queue ---
            await queue.join()

            # --- PASS 2: retry failures ---
            failed_indices = [i for i, res in enumerate(extracted) if res and res.startswith("#")]
            if failed_indices:
                ui.log(f"Main queue finished with {len(failed_indices)} errors. Starting retry pass...", "bold yellow")
                for idx in failed_indices:
                    ui.log(f"Enqueuing retry for: {os.path.basename(links[idx])}", "yellow")
                    await queue.put((idx, links[idx]))
                await queue.join()

            for worker_task in workers:
                worker_task.cancel()
            await asyncio.gather(*workers, return_exceptions=True)

    # newline="\n": on Windows open() in text mode would turn "\n" into
    # "\r\n", polluting every URL with a trailing \r that breaks the
    # dlproxy signature when pasted into IDM (403).
    with open(OUTPUT_FILE, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(extracted))

    elapsed_total = time.time() - ui.start_time
    ui.console.print("\n" + "=" * 60, style="bold blue")
    ui.console.print("                  EXTRACTION SUMMARY", style="bold green")
    ui.console.print("=" * 60, style="bold blue")
    ui.console.print(f"Total Processed  : {len(links)}", style="white")
    ui.console.print(f"Successfully Done: {ui.successful}", style="bold green")
    ui.console.print(f"Failed Count     : {ui.failed}", style="bold red")
    ui.console.print(f"Success Rate     : {(ui.successful / len(links)) * 100:.1f}%", style="yellow")
    ui.console.print(f"Time Taken       : {elapsed_total:.1f} seconds", style="cyan")
    ui.console.print("=" * 60 + "\n", style="bold blue")

if __name__ == "__main__":
    asyncio.run(main())
