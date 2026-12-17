"""Run with python3 apps/web/tests/auth-forms.py against isolated Next dev
on 127.0.0.1:3187 (Python Playwright and Chromium on PATH). For private
routes call check(browser, session) with in-memory Playwright storage_state()
from a synthetic confirmed user without memberships. Never use live sessions.
"""
import re
from shutil import which
from urllib.parse import unquote
from playwright.sync_api import expect, sync_playwright

ORIGIN = "http://127.0.0.1:3187"
PUBLIC = {
    "login": ["password"],
    "signup": ["password", "password confirmation"],
    "forgot-password": [],
}
PRIVATE = {
    "reset-password": ["new password", "new password confirmation"],
    "account": ["current password"],
    "onboarding": [],
}


def check(browser, session=None):
    for path, labels in (PRIVATE if session else PUBLIC).items():
        for mode in ("disabled", "delayed", "desktop"):
            mobile = mode == "delayed"
            page = browser.new_page(
                storage_state=session, java_script_enabled=mode != "disabled",
                service_workers="block", has_touch=mobile,
                viewport={"width": 390 if mobile else 1440, "height": 844 if mobile else 900},
            )
            blocked, scripts = [], []
            loading = mobile
            url = ORIGIN + "/" + path

            def intercept(route):
                request = route.request
                if (not request.url.startswith(ORIGIN + "/") or request.method != "GET"
                        or re.search(r"marker48|password=|email=|token=|phone=|address=|name=",
                                     unquote(request.url), re.I)
                        or (request.is_navigation_request() and request.url != url)):
                    blocked.append(request.method)
                    route.abort()
                elif loading and request.resource_type == "script":
                    scripts.append(route)
                else:
                    route.continue_()

            page.route("**/*", intercept)
            page.goto(url, wait_until="commit")
            form = page.locator("form").filter(has=page.locator("fieldset > legend")).last
            button = form.locator('button[type="submit"]')
            expect(form).to_have_attribute("method", "post", timeout=30000)
            if mode != "desktop":
                expect(form.get_by_text("This form requires JavaScript", exact=False)).to_be_visible()
                expect(button).to_be_disabled()
                assert not form.locator("input:enabled, textarea:enabled, select:enabled").count()
                form.evaluate("""f => {
                    for (const i of f.querySelectorAll('input,textarea')) i.value='marker48@example.invalid'
                    f.querySelector('button[type=submit]').click()
                }""")
                page.keyboard.press("Enter")
                page.wait_for_timeout(150)
            if mobile:
                assert scripts
                loading = False
                for route in scripts:
                    route.continue_()
            if mode != "disabled":
                expect(button).to_be_enabled(timeout=30000)
                fields = form.locator('input[type=password]')
                assert fields.count() == len(labels)
                for field, label in zip(fields.all(), labels):
                    field = form.locator("#" + field.get_attribute("id"))
                    current = path in ("login", "account")
                    expect(field).to_have_attribute("autocomplete", "current-password" if current else "new-password")
                    assert field.evaluate("i => i.required && i.maxLength === 128")
                    if not current:
                        expect(field).to_have_attribute("minlength", "8")
                    field.fill("marker48")
                    toggle = form.get_by_role("button", name="Show " + label, exact=True)
                    expect(toggle).to_have_attribute("type", "button")
                    if mobile:
                        toggle.tap()
                    else:
                        field.press("Tab")
                        expect(toggle).to_be_focused()
                        toggle.press("Space")
                    hide = form.get_by_role("button", name="Hide " + label, exact=True)
                    expect(hide).to_be_visible()
                    assert fields.count() == len(labels) - 1
                    hide.press("Enter")
                    expect(toggle).to_be_focused()
                    expect(field).to_have_value("marker48")
                    field.focus()
                    toggle.click()
                    expect(field).to_be_focused()
                    hide.click()
                assert page.evaluate("document.documentElement.scrollWidth <= innerWidth")
            assert not blocked and page.url == url
            history = page.context.new_cdp_session(page).send("Page.getNavigationHistory")
            assert all(e["url"] in ("about:blank", url) for e in history["entries"])
            page.close()
            print(path, mode, "passed", flush=True)


if __name__ == "__main__":
    with sync_playwright() as playwright:
        check(playwright.chromium.launch(executable_path=which("chromium")))
