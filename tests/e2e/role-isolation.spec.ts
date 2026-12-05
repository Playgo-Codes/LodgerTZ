import { test, expect } from '@playwright/test'

test('demo receptionist login and room board', async ({ page }) => {
  await page.goto('/')
  await page.getByRole('button', { name: 'Receptionist', exact: true }).click()
  await expect(page).toHaveURL(/\/reception\/dashboard/)
  await expect(page.getByText('RECEPTIONIST')).toBeVisible()
  await page.getByRole('button', { name: 'Rooms' }).click()
  await expect(page.getByText('Room board')).toBeVisible()
})

test('role direct URL access is rejected', async ({ page }) => {
  await page.goto('/tra/dashboard')
  await expect(page).toHaveURL(/\/login/)
})

test('a receptionist cannot open another portal directly', async ({ page }) => {
  await page.goto('/login')
  await page.getByRole('button', { name: 'Receptionist', exact: true }).click()
  await page.evaluate(() => {
    window.history.pushState({}, '', '/tra/dashboard')
    window.dispatchEvent(new PopStateEvent('popstate'))
  })
  await expect(page).toHaveURL(/\/unauthorized/)
  await expect(page.getByRole('heading', { name: 'Unauthorized access' })).toBeVisible()
})
